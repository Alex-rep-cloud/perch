import AppKit
import AVFoundation
import Carbon.HIToolbox

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

final class AppDelegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    private let engine = Engine()
    private lazy var agent: Assistant = Config.load().panel == "api" ? Agent(engine: engine) : ClaudeCode()
    private var server: Server!, status: NSStatusItem!, panel: KeyPanel!
    private let field = NSTextField(), output = NSTextView(), scroll = NSScrollView(), context = NSTextField(labelWithString: "")
    private var hotkeys: [EventHotKeyRef?] = []
    private var screen: String?, screenApp: String?, task: Task<Void, Never>?
    private var trustTimer: Timer?
    private let voice = Voice(), ear = Ear()
    private lazy var pointer = Pointer(engine: engine)
    private var talking = false, lastHeard = 0.0, sentenceAt = 0.0, sentScreen = "", stopSaid = false, idleTimer: Timer?
    private var pressedAt = 0.0
    private let feather = Feather()
    private var featherOn = false
    // While it listens and works, Perch is only the icon at the edge; the box is for typing and for reading at length.
    private let badge = Badge()
    private var hearing = false, acting = false, asking = false, control: CGRect?, answerFrom = 0, partial = "", cutOff = (word: "", at: 0.0), escape: EventHotKeyRef?
    static let boxWidth: CGFloat = 380, answerHeight: CGFloat = 220
    // Instant commands: `quick` while one runs, `later` what was said meanwhile, `stale` when the screen may differ from what was read.
    private var quick = false, later: [(text: String, flow: Flow?)] = [], stale = false, stops = 0
    private var lastScroll: (command: Instant.Command, at: Double, app: String)?
    private var busy: Bool { task != nil || quick }
    // Acting while the person speaks: the sentence being said, and the one before it when its final words are still to come.
    private lazy var pointAndAsk = PointAndAsk()
    private var speaking = Config.load().speaking, flow: Flow?, past: Flow?, leads: [String] = []
    private lazy var perform: ([String: Any]) -> (Output, Bool) = { [engine] in engine.run("act", $0) }
    private lazy var live = Live(engine: engine)
    private var screenSeen: Seen?          // the reading `screen` was made from
    // Pictures: where the pointer was when the key went down, and the button shown while the permission is missing.
    private var pressSpot: CGPoint?, plea: String?
    private let permit = NSButton(title: "Can’t take pictures yet. Turn on Screen Recording…", target: nil, action: nil)

    func applicationDidFinishLaunching(_: Notification) {
        if Twin.leave() { return }          // before any shortcut or connection
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = Feather.menuIcon()
        status.button?.imagePosition = .imageLeading
        if agent is ClaudeCode { setUpPointAndAsk(); pointAndAsk.on = Config.load().pointAndAsk }
        registerHotkeys(); buildMenu(); buildPanel(); setUpEar()
        engine.approve = { [weak self] q in
            guard let self else { return false }
            let (frame, lines, message) = self.engine.about
            return self.question(q, yes: "Allow", detail: (lines + ["Asked through Perch."]).joined(separator: "\n"), message: message, near: frame)
        }
        badge.clicked = { [weak self] in self?.openBox(keep: true) }
        badge.halted = { [weak self] in self?.halt() }
        engine.pictured = { [weak self] app in DispatchQueue.main.async { self?.badge.picture(of: app) } }
        Hand.marker = Policy.dir.appendingPathComponent("mouse-held"); if Hand.recover() { NSLog("Perch: let go of a mouse button that an interrupted drag had left down") }
        setUpMouse(); letGoOnQuit()
        showFeather()
        engine.activity = { [weak self] s in DispatchQueue.main.async { self?.status.button?.title = s.map { " " + $0 } ?? "" } }
        server = Server(engine: engine, path: Server.defaultPath) { [weak self] who in
            self?.question("Let \(who) use your Mac through Perch?", yes: "Allow", detail: "It can read and act in your apps until it disconnects. ⌃⌥⎋ stops it at any time.") ?? false
        }
        server.trusted = { [weak self] pid in DispatchQueue.main.sync { self?.agent as? ClaudeCode }?.owns(pid) ?? false }
        (agent as? ClaudeCode)?.live = live; engine.stepped = { [live] in live.stepped($0) }
        server.live = { [live] in live.call($0, $1, $2) }; setLive(quiet: true)
        do { try server.start() } catch { NSLog("Perch: \((error as? Fail)?.msg ?? "\(error)")") }
        if !AXIsProcessTrusted() {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            trustTimer = .scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in if AXIsProcessTrusted() { t.invalidate(); self?.buildMenu() } }
        }
    }

    // The mouse, while a drag has it.
    private var handArea: CGRect?, took = false, signals: [DispatchSourceSignal] = []
    private func setUpMouse() {
        engine.usingMouse = { [weak self] way in DispatchQueue.main.async {
            guard let self else { return }
            self.handArea = way.map { Spot.flip($0, top: NSScreen.screens.first?.frame.height ?? 0) }; self.badge.mouse(way != nil); self.keepClear()
            // The hand on the icon says enough, and the feather must not be in a picture.
            if way != nil, self.feather.state != .hidden { self.feather.hide() }
        } }
        // Same as Stop: Claude is told, and nothing goes on until the person says what next.
        engine.takenOver = { [weak self] in DispatchQueue.main.async { guard let self else { return }; self.took = true; self.halt(); self.badge.tell("The mouse is yours. What next?") } }
    }
    /// No button stays down when Perch goes, also when it is told to by a signal.
    private func letGoOnQuit() {
        for s in [SIGTERM, SIGINT, SIGHUP] {
            signal(s) { _ in }           // not ignored: programs started from here would inherit that
            let d = DispatchSource.makeSignalSource(signal: s, queue: .global(qos: .userInteractive))
            d.setEventHandler { [engine] in engine.mouse.letGo(); signal(s, SIG_DFL); kill(getpid(), s) }; d.resume(); signals.append(d)
        }
    }
    func applicationWillTerminate(_: Notification) { engine.mouse.letGo() }
    /// The button under the answer: the latest area screenshot, shown in Finder.
    @objc private func showShot() { if let u = engine.lastShot { NSWorkspace.shared.activateFileViewerSelecting([u]) } }

    // MARK: menu

    private func buildMenu() {
        let m = NSMenu()
        func add(_ t: String, _ s: Selector?) { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self; m.addItem(i) }
        add("Ask Perch  (⌥Space: tap and talk, or hold while talking)", #selector(ask))
        add("Type to Perch", #selector(typeTo))
        add(engine.stopped ? "Resume" : "Stop everything  (⌃⌥⎋)", engine.stopped ? #selector(resume) : #selector(stopAll))
        m.addItem(.separator())
        add(AXIsProcessTrusted() ? "Accessibility: on" : "Turn on Accessibility…", AXIsProcessTrusted() ? nil : #selector(openAX))
        add(CGPreflightScreenCaptureAccess() ? "Screen Recording: on" : "Turn on Screen Recording…  (optional)", CGPreflightScreenCaptureAccess() ? nil : #selector(askScreen))
        if Config.load().panel == "api" { add("Set Claude API key…", #selector(setKey)) }
        else { add(ClaudeCode.binary == nil ? "Panel: Claude Code is not installed" : "Panel: uses your Claude plan", nil) }
        let v = Config.load().voice, langs = NSMenu(), top = NSMenuItem(title: "Voice: " + (Config.load().voice == "off" ? "off" : "on, " + Self.name(Config.load().voice)), action: nil, keyEquivalent: "")
        add((v == "off" ? "Turn voice on" : "Turn voice off") + (voiceKeys.isEmpty ? "" : "  (\(voiceKeys))"), #selector(toggleVoice))
        var seen = Set<String>()
        for id in Locale.preferredLanguages + ["off"] where seen.insert(id.hasPrefix("off") ? id : String(id.prefix(2))).inserted {
            let i = NSMenuItem(title: id == "off" ? "Off" : Locale.current.localizedString(forLanguageCode: id) ?? id, action: #selector(pickVoice(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = id; i.state = v.prefix(2) == id.prefix(2) ? .on : .off; langs.addItem(i)
        }
        langs.addItem(.separator())
        let w = NSMenuItem(title: "Listen for “Perch”", action: #selector(toggleWake), keyEquivalent: ""); w.target = self; w.state = Config.load().wake && v != "off" ? .on : .off; langs.addItem(w)
        top.submenu = langs; m.addItem(top)
        let f = NSMenuItem(title: "Show the feather", action: #selector(toggleFeather), keyEquivalent: ""); f.target = self; f.state = Config.load().feather ? .on : .off; m.addItem(f)
        if agent is ClaudeCode {
            let l = NSMenuItem(title: "Live mode (prototype)", action: #selector(toggleLive), keyEquivalent: ""); l.target = self; l.state = Config.load().live ? .on : .off; m.addItem(l)
            if live.on, !live.lines.isEmpty { let t = NSMenuItem(title: "Live mode: last times", action: nil, keyEquivalent: ""), s = NSMenu(); live.lines.forEach { s.addItem(withTitle: $0, action: nil, keyEquivalent: "") }; t.submenu = s; m.addItem(t) }
        }
        let s = NSMenuItem(title: "Act while I speak (prototype)", action: #selector(toggleSpeaking), keyEquivalent: ""); s.target = self; s.state = speaking ? .on : .off; m.addItem(s)
        if speaking, !leads.isEmpty { let t = NSMenuItem(title: "Act while I speak: last times", action: nil, keyEquivalent: ""), s = NSMenu(); leads.reversed().forEach { s.addItem(withTitle: $0, action: nil, keyEquivalent: "") }; t.submenu = s; m.addItem(t) }
        if agent is ClaudeCode {
            let c = NSMenuItem(title: "Point and ask (prototype)", action: #selector(togglePointAndAsk), keyEquivalent: ""); c.target = self; c.state = pointAndAsk.on ? .on : .off; m.addItem(c)
            if pointAndAsk.on, !pointAndAsk.lines.isEmpty { let t = NSMenuItem(title: "Point and ask: last times", action: nil, keyEquivalent: ""), s = NSMenu(); pointAndAsk.lines.reversed().forEach { s.addItem(withTitle: $0, action: nil, keyEquivalent: "") }; t.submenu = s; m.addItem(t) }
        }
        add("App limits…", #selector(openPolicy))
        m.addItem(.separator())
        add("Quit Perch", #selector(quit))
        status.menu = m
    }
    @objc private func toggleFeather() { Config.save("feather", Config.load().feather ? "off" : "on"); showFeather(); buildMenu() }
    @objc private func toggleSpeaking() { speaking.toggle(); Config.save("speaking", speaking ? "on" : "off"); flow = nil; past = nil; leads = []; report("Act while I speak: \(speaking ? "on" : "off")"); buildMenu() }
    @objc private func togglePointAndAsk() { pointAndAsk.on.toggle(); Config.save("pointAndAsk", pointAndAsk.on ? "on" : "off"); pointAndAsk.warm(); report(pointAndAsk.on ? "Point and ask on. Point at something and ask “What’s this?”" : "Point and ask off"); buildMenu() }
    /// The short answer beside the icon while it is said; the ear is closed meanwhile, so that Perch does not listen to itself.
    private func setUpPointAndAsk() {
        pointAndAsk.heard = { [weak self] in guard let self, self.task != nil else { return }; self.hear($0) }
        pointAndAsk.mouth.changed = { [weak self] on in
            guard let self else { return }
            self.lastHeard = nowMs()
            if on { self.ear.muted = true; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if !self.hearing && !self.pointAndAsk.mouth.speaking { self.ear.muted = false } }
            if self.status != nil { self.buildMenu() }
        }
    }
    @objc private func toggleLive() { Config.save("live", Config.load().live ? "off" : "on"); setLive(); buildMenu() }
    /// As config.json says, once nothing runs. Claude Code gets its instructions when it starts, so it starts anew, and the conversation with it.
    private func setLive(quiet: Bool = false) {
        guard let cc = agent as? ClaudeCode, Config.load().live != live.on else { return }
        if busy { report("Live mode changes when this task is done"); return }
        let was = cc.running; if was { cc.reset() }
        live.on = !live.on; sentScreen = ""; mood()
        if was { cc.warm() }
        if status != nil && !quiet { report("Live mode \(live.on ? "on" : "off")" + (was ? ". Claude Code restarted, so this is a new conversation." : "")) }
    }
    @objc private func typeTo() { openBox() }
    private func showFeather() {
        featherOn = Config.load().feather
        engine.cue = { [weak self] c in DispatchQueue.main.async { self?.cued(c) } }
        if !featherOn { feather.hide() }
    }
    private func cued(_ c: Cue) {
        acting = c.kind == .work; asking = c.kind == .ask
        control = c.frame.map { Spot.flip($0, top: NSScreen.screens.first?.frame.height ?? 0) }
        // The feather marks controls; without one the icon says enough.
        if featherOn && (c.frame != nil || feather.state != .hidden) { feather.take(c, busy: task != nil) }
        mood(); keepClear()
        if c.kind == .work && busy && !c.label.isEmpty && !panel.isVisible && nowMs() > quietUntil { badge.tell(c.label, for: 2.5) }
    }
    /// The icon stays off the control in use and off any question. An area as large as a page does not count as a control.
    private func keepClear() {
        let tall = (NSScreen.main?.frame.height ?? 900) / 3
        badge.avoid = (control.map { $0.height < tall ? [$0] : [] } ?? []) + open.map(\.0.frame) + [handArea].compactMap { $0 }
    }
    /// What the icon shows, and whether it is there at all.
    private func mood() {
        if live.on { live.follow.on = talking || task != nil }
        if talking || hearing || busy { badge.show(busy ? asking ? .asking : acting ? .working : .thinking : .listening) }
        else if !badge.leaving { badge.leave(badge.mood == .listening ? .idle : .done) }
    }
    @objc private func toggleWake() { Config.save("wake", Config.load().wake ? "off" : "on"); if !talking { ear.stop(); standby() }; buildMenu() }
    @objc private func pickVoice(_ i: NSMenuItem) {
        guard let id = i.representedObject as? String else { return }
        if id == "off" { voiceOff(); return }
        turn += 1; pending = nil; let me = turn
        status.button?.title = " Getting voice language…"
        Task { @MainActor in
            do { try await Voice.install(id); status.button?.title = ""; if me == turn { voiceOn(id) } }
            catch { status.button?.title = " Voice language failed" }
            buildMenu()
        }
    }

    // Voice on and off, from any app. `pending` while the language is being looked up, `turn` so that only the last wish counts.
    private var pending: Bool?, turn = 0, voiceHeld = false, voiceKeys = "", quietUntil = 0.0
    private var isLocked = { Engine.locked }, hasLanguage = Voice.installed, micRefused = { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)) }
    private static func name(_ id: String) -> String { Locale(identifier: "en").localizedString(forLanguageCode: String(id.prefix(2))) ?? id }

    /// One turn per press, however long the keys are held.
    private func voiceKey(down: Bool) { if down && !voiceHeld { toggleVoice() }; voiceHeld = down }
    @objc private func toggleVoice() {
        if isLocked() { return }
        if engine.stopped { report("Perch is stopped. Choose Resume in its menu first.", bad: true); return }
        if pending ?? (Config.load().voice != "off") { voiceOff(); showVoice(false); return }
        let c = Config.load(), id = c.lastVoice ?? Config().voice
        if micRefused() { report("Voice is still off: Perch may not use the microphone. Turn it on in System Settings > Privacy & Security > Microphone.", bad: true); return }
        turn += 1; pending = true; let me = turn
        Task { @MainActor in
            let there = await hasLanguage(id)
            guard me == turn else { return }
            pending = nil
            if !there { report("Voice is still off: \(Self.name(id)) is not on this Mac yet. Choose it in Perch menu > Voice to download it.", bad: true); return }
            voiceOn(id); showVoice(true)
        }
    }
    private func voiceOn(_ id: String) { turn += 1; pending = nil; Config.saveVoice(id); ear.stop(); standby(); field.placeholderString = "Tap ⌥Space to talk, or type"; if status != nil { buildMenu() } }
    /// The microphone closes at once. Work goes on.
    private func voiceOff() {
        turn += 1; pending = nil; pressedAt = 0
        Config.saveVoice("off")         // first, so that nothing opens the microphone again
        voice.cancel(); ear.stop(); ear.muted = false
        if hearing { heardOut() }
        endTalk(hide: false); field.placeholderString = "Ask, or say what to do"
        if status != nil { buildMenu() }
    }
    private func showVoice(_ on: Bool) { note(on ? "Voice on" : "Voice off"); quietUntil = nowMs() + 1500; badge.voice(on) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func openAX() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
    /// Pressed by the person: macOS then lists Perch, and asks the first time.
    @objc private func askScreen() { if Self.testing { settingsOpened += 1; return }; CGRequestScreenCaptureAccess(); NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
    private(set) var settingsOpened = 0
    @objc private func openPolicy() {
        if !FileManager.default.fileExists(atPath: Policy.file.path) { try? Data("{\n  \"apps\": {\n    \"com.example.app\": \"view\"\n  }\n}\n".utf8).write(to: Policy.file) }
        NSWorkspace.shared.activateFileViewerSelecting([Policy.file])
    }
    @objc private func setKey() {
        let a = NSAlert(), f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        a.messageText = "Claude API key"; a.informativeText = "Only the panel needs it. It is kept in your Keychain."
        a.accessoryView = f; a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true); a.window.initialFirstResponder = f
        if a.runModal() == .alertFirstButtonReturn, !f.stringValue.isEmpty { _ = Credential.save(f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
    @objc private func stopAll() { engine.stopped = true; pointAndAsk.stop(); voice.cancel(); if quick { halt() }; endTalk(hide: false); ear.stop(); task?.cancel(); buildMenu(); status.button?.title = " Stopped"; heardOut(); badge.hide(); if featherOn && feather.state != .hidden { feather.fail("Stopped") } }
    @objc private func resume() { engine.stopped = false; buildMenu(); status.button?.title = ""; standby() }

    // MARK: self-test

    static var testing = false
    /// Draws the panel and a question off screen and saves them, to check the layout.
    func render(to dir: String) {
        Self.testing = true
        DispatchQueue.main.sync {
            buildPanel(); panel.setFrameOrigin(NSPoint(x: -5000, y: -5000)); panel.orderBack(nil)
            field.stringValue = "Rename this note to Groceries"; scroll.isHidden = false; context.stringValue = "menu File > Rename…, type"
            output.string = "Renamed the note to Groceries. The old title is still in the first line, so you may want to change that too."; resize()
        }
        DispatchQueue.global().async { _ = self.question("Click “Send” in Mail?", yes: "Allow", detail: "Asked by Claude through Perch.") }
        usleep(1_200_000)       // until Allow can be pressed
        DispatchQueue.main.sync { save(panel, "panel.png", dir); if let q = open.first { save(q.0, "question.png", dir); q.1(false) } }
        renderFeather(to: dir)
    }

    /// Puts a question off screen and clicks Allow the way the window server would, after `ms`. True when that counted as yes.
    func clickAllow(after ms: Double, by press: @escaping (NSButton) -> Void) -> Bool {
        Self.testing = true
        var said = false; let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { said = self.question("Test?", yes: "Allow", detail: ""); done.signal() }
        usleep(UInt32(ms * 1000))
        func buttons(_ v: NSView) -> [NSButton] { (v as? NSButton).map { [$0] } ?? v.subviews.flatMap(buttons) }
        DispatchQueue.main.async { if let p = self.open.first?.0, let b = buttons(p.contentView!).first(where: { $0.title == "Allow" }) { press(b) } }
        usleep(250_000)
        DispatchQueue.main.async { self.open.first?.1(false) }
        done.wait(); return said
    }

    private func save(_ w: NSWindow, _ n: String, _ dir: String) {
        let v = w.styleMask.contains(.titled) ? w.contentView!.superview! : w.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + n))
    }
    /// One of Perch's own windows as the screen shows it, placed out of sight. Own windows need no permission.
    private static func shot(_ w: NSWindow) -> CGImage? {
        typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        w.setFrameOrigin(NSPoint(x: -5000, y: -5000)); w.orderFrontRegardless(); w.displayIfNeeded(); CATransaction.flush(); RunLoop.main.run(until: Date() + 0.08)
        defer { if w is Badge.Quiet { w.orderOut(nil) } }
        return unsafeBitCast(f, to: F.self)(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue()       // this window only, without its shadow, sharp
    }
    /// Every state of the feather, and a question beside a control, on light and dark windows.
    private func renderFeather(to dir: String) {
        // Sending in the Claude app: a message long enough to scroll.
        let long = (1...30).map { "\($0). Water the roses early, before the sun is on them." }.joined(separator: "\n")
        for (n, m) in [("short", "Please water the roses.\nThank you!"), ("long", long)] {
            DispatchQueue.global().async { _ = self.question("Send this message in Claude?", yes: "Allow", detail: "To: “Garden plans”\nAsked through Perch.", message: m) }
            usleep(1_200_000)
            DispatchQueue.main.sync {
                guard let q = open.first, let i = Self.shot(q.0) else { print("FAIL  no picture of the send question"); return }
                try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/send-\(n).png")); q.1(false)
            }
        }
        DispatchQueue.global().async { _ = self.question("Click “Send” in Mail?", yes: "Allow", detail: "To: Ada Lovelace\nMessage: “Hello Ada, here are the notes.”\nAsked through Perch.") }
        usleep(1_200_000)
        DispatchQueue.main.sync {
            let ask = open.first!.0, v = ask.contentView!.superview!, qr = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: qr); open.first?.1(false)
            func picture(_ size: NSSize, _ name: String, _ draw: (CGContext) -> Void) {
                let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                r.size = size; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
                draw(NSGraphicsContext.current!.cgContext); NSGraphicsContext.restoreGraphicsState()
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
            }
            func control(_ t: String, _ f: NSRect, _ dark: Bool) {
                NSColor(white: dark ? 0.32 : 0.9, alpha: 1).setFill(); NSBezierPath(roundedRect: f, xRadius: 6, yRadius: 6).fill()
                (t as NSString).draw(at: NSPoint(x: f.minX + 10, y: f.midY - 8), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: dark ? NSColor.white : .black])
            }
            func feather(_ size: NSSize, _ set: (Feather) -> Void, _ wait: Double, _ g: CGContext) {
                let f = Feather(); f.unseen = true; f.still = { false }; f.screens = { [NSRect(origin: .zero, size: size)] }; f.home = { NSPoint(x: size.width / 2, y: size.height / 2) }
                Feather.level = 0.05; set(f); let t0 = CACurrentMediaTime(); for i in 1...40 { f.tick(t0 + wait * Double(i) / 40) }
                let o = f.window.frame.origin
                g.saveGState(); g.setAlpha(f.window.alphaValue); g.translateBy(x: o.x, y: o.y); f.window.contentView!.layer!.render(in: g); g.restoreGState()
            }
            let top = NSScreen.screens.first?.frame.height ?? 0
            for dark in [false, true] {
                let tone = dark ? "dark" : "light", back = NSColor(white: dark ? 0.12 : 0.98, alpha: 1), size = NSSize(width: 260, height: 150), key = NSRect(x: 70, y: 55, width: 120, height: 28)
                let cue = { (k: Cue.Kind, l: String) in Cue(kind: k, frame: Spot.flip(key, top: top), label: l) }
                let all: [(String, Double, (Feather) -> Void)] = [
                    ("listening", 0.7, { $0.talking = true }), ("thinking", 0.6, { $0.talking = true; $0.think() }), ("working", 1, { $0.take(cue(.work, "Typing in Search"), busy: true) }),
                    ("asking", 1, { $0.take(cue(.ask, ""), busy: true) }), ("done", 0.5, { $0.talking = true; $0.finish() }), ("failed", 1, { $0.fail("That did not work") })]
                func cell(_ i: Int, _ g: CGContext) {
                    back.setFill(); NSRect(origin: .zero, size: size).fill()
                    if i == 2 || i == 3 { control(i == 2 ? "Search" : "Send", key, dark) }
                    feather(size, all[i].2, all[i].1, g)
                }
                for i in all.indices { picture(size, "feather-\(all[i].0)-\(tone).png") { cell(i, $0) } }
                picture(NSSize(width: 780, height: 340), "feather-all-\(tone).png") { g in
                    back.setFill(); NSRect(x: 0, y: 0, width: 780, height: 340).fill()
                    for i in all.indices {
                        g.saveGState(); g.translateBy(x: CGFloat(i % 3) * 260, y: i < 3 ? 170 : 0); cell(i, g)
                        (all[i].0 as NSString).draw(at: NSPoint(x: 10, y: 6), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.gray]); g.restoreGState()
                    }
                }
                // The icon in each state, one line, the bubble and the box.
                func icon(_ g: CGContext, _ at: NSPoint, _ m: Badge.Mood, _ then: (Badge) -> Void = { _ in }) {
                    let b = Badge(); b.unseen = true; b.still = { false }; Feather.level = m == .listening ? 0.05 : 0
                    b.show(m, on: NSRect(x: -400, y: -400, width: 1000, height: 1000)); then(b); let t0 = CACurrentMediaTime(); for i in 1...20 { b.tick(t0 + 0.035 * Double(i)) }
                    func paint(_ w: NSWindow, _ x: CGFloat, _ y: CGFloat) { if let i = Self.shot(w) { g.draw(i, in: CGRect(x: x, y: y, width: w.frame.width, height: w.frame.height)) } else { print("FAIL  no picture of the icon") } }
                    let home = b.icon.frame, beside = [(b.bubble, !b.text.isEmpty), (b.line, !b.heard.isEmpty)].filter(\.1).map { ($0.0, $0.0.frame) }
                    paint(b.icon, at.x, at.y)
                    for (w, f) in beside { paint(w, at.x + f.minX - home.minX, at.y + f.minY - home.minY) }
                }
                picture(NSSize(width: 260, height: 150), "voice-\(tone).png") { g in
                    back.setFill(); NSRect(x: 0, y: 0, width: 260, height: 150).fill()
                    icon(g, NSPoint(x: 180, y: 80), .idle) { $0.voice(true) }; icon(g, NSPoint(x: 180, y: 10), .idle) { $0.voice(false) }
                }
                picture(NSSize(width: 400, height: 260), "picture-\(tone).png") { g in
                    back.setFill(); NSRect(x: 0, y: 0, width: 400, height: 260).fill()
                    icon(g, NSPoint(x: 330, y: 190), .thinking) { $0.picture(of: "Safari") }
                    icon(g, NSPoint(x: 330, y: 135), .working) { $0.mouse(true) }
                    icon(g, NSPoint(x: 330, y: 50), .done) { $0.say("The page is a harvest report for the garden club. I can’t tell the colours of the chart from its text.", offer: ("Perch can’t take pictures yet: Screen Recording is off.", "Open System Settings…", {})) }
                }
                let moods: [(String, Badge.Mood)] = [("listening", .listening), ("thinking", .thinking), ("working", .working), ("needs you", .asking), ("done", .done), ("failed", .failed)]
                picture(NSSize(width: 560, height: 390), "icon-\(tone).png") { g in
                    back.setFill(); NSRect(x: 0, y: 0, width: 560, height: 390).fill()
                    for (i, m) in moods.enumerated() { icon(g, NSPoint(x: 20 + i * 90, y: 310), m.1); (m.0 as NSString).draw(at: NSPoint(x: 24 + i * 90, y: 290), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.gray]) }
                    icon(g, NSPoint(x: 480, y: 160), .working) { $0.tell("Typing in Search"); $0.over = true }
                    icon(g, NSPoint(x: 480, y: 225), .listening) { $0.tell("Put Ada in the name field and then press the green button on the left") }
                    icon(g, NSPoint(x: 480, y: 90), .done) { $0.say("Renamed the note to Groceries. The old title is still in the first line, so you may want to change that too.") }
                    icon(g, NSPoint(x: 480, y: 10), .failed) { $0.say("Not done: no button called “Save as copy”") }
                }
                panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                for (name, q, a, n) in [("empty", "", "", ""), ("answer", "", "Renamed the note to Groceries. The old title is still in the first line, so you may want to change that too.", "Done  ·  esc to close"), ("long", "What else?", String(repeating: "A longer answer that has to be scrolled to be read in full. ", count: 20), "")] {
                    field.stringValue = q; output.string = a; scroll.isHidden = a.isEmpty; note(n)
                    panel.contentView!.layoutSubtreeIfNeeded(); panel.displayIfNeeded(); RunLoop.main.run(until: Date() + 0.15)
                    picture(NSSize(width: 420, height: panel.frame.height + 40), "box-\(name)-\(tone).png") { g in
                        back.setFill(); NSRect(x: 0, y: 0, width: 420, height: panel.frame.height + 40).fill()
                        if let i = Self.shot(panel) { g.draw(i, in: CGRect(x: 20, y: 20, width: panel.frame.width, height: panel.frame.height)) } else { print("FAIL  no picture of the box") }
                    }
                }
                let big = NSSize(width: 640, height: 400), send = NSRect(x: 420, y: 300, width: 90, height: 28)
                picture(big, "approval-\(tone).png") { g in
                    back.setFill(); NSRect(origin: .zero, size: big).fill(); control("Send", send, dark)
                    if let at = Spot.beside(send, v.bounds.size, [NSRect(origin: .zero, size: big)]) { NSColor.gray.setStroke(); NSBezierPath(rect: NSRect(origin: at, size: v.bounds.size)).stroke(); qr.draw(in: NSRect(origin: at, size: v.bounds.size)) }
                    feather(big, { $0.take(Cue(kind: .ask, frame: Spot.flip(send, top: top)), busy: true) }, 1, g)
                }
            }
        }
    }

    /// The path from words to work, with a stand-in for Claude and only this process in reach.
    func rehearse(_ a: Assistant) {
        Self.testing = true; engine.onlyPid = getpid(); buildPanel(); agent = a; badge.unseen = true; feather.unseen = true
        badge.clicked = { [weak self] in self?.openBox(keep: true) }; badge.halted = { [weak self] in self?.halt() }
        engine.cue = { [weak self] c in DispatchQueue.main.async { self?.cued(c) } }
        setUpMouse()
    }
    var parts: (engine: Engine, badge: Badge, box: NSPanel, questions: Int) { (engine, badge, panel, open.count) }
    func pair(_ q: Assistant?, at p: @escaping () -> CGPoint) { setUpPointAndAsk(); if let q { pointAndAsk.quick = q }; pointAndAsk.mouth.unheard = true; pointAndAsk.on = q != nil; pointerAt = p }
    var helper: PointAndAsk { pointAndAsk }
    var earMuted: Bool { ear.muted }
    func speak(_ t: String) { heard(.sentence(t), nowMs()) }
    func half(_ t: String) { heard(.partial(t), nowMs()) }
    func first(_ t: String) { firstHeard(t) }
    func begins() { heard(.began, nowMs()) }
    func actEarly(_ on: Bool, _ f: (([String: Any]) -> (Output, Bool))? = nil) { speaking = on; flow = nil; past = nil; leads = []; if let f { perform = f } }
    var early: [String] { leads }
    func type(_ t: String) { field.stringValue = t; submit() }
    var listening: Bool { talking }
    var shownText: String { output.string }
    func talk(_ on: Bool) { talking = on; mood() }
    func hint(_ c: Cue) { cued(c) }
    func key(_ down: Bool) { voiceKey(down: down) }
    func pretend(locked: Bool = false, language: Bool = true, micRefused no: Bool = false) { isLocked = { locked }; hasLanguage = { _ in usleep(30_000); return language }; micRefused = { no } }
    func everythingStopped(_ on: Bool) { engine.stopped = on }
    var earOpen: Bool { ear.running || voice.listening }
    var startsListening: Int { standbys }
    func askSomething() { DispatchQueue.global().async { _ = self.question("Test?", yes: "Allow", detail: "") } }
    var typed: String { field.stringValue }
    func draft(_ s: String) { field.stringValue = s }
    func openForTest() { openBox() }
    func write(_ s: String) { output.string = s; scroll.isHidden = s.isEmpty; resize() }
    func boxPlace(_ v: CGRect, _ h: CGFloat) -> CGRect { place(v); var f = panel.frame; f.origin.y += f.height - h; f.size.height = h; return f }
    func said(_ t: String) { utter(t) }
    var pretend: String? { get { Self.front } set { Self.front = newValue } }       // the app in front, whatever the person is doing meanwhile
    private static var front: String?
    func stopNow() { halt() }
    var permitShown: Bool { !permit.isHidden }
    var note: String { context.stringValue }
    var idle: Bool { !busy }

    // MARK: questions

    private var open: [(NSPanel, (Bool) -> Void)] = []

    /// Blocks the calling (background) thread until the person clicks. No answer in 60 s means no.
    /// All of a message, never cut: as tall as it needs, then it scrolls, with the bar always visible.
    private static func whole(_ s: String) -> NSView {
        let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 364, height: 10)), box = NSScrollView()
        v.string = s; v.isEditable = false; v.font = .systemFont(ofSize: 12); v.textContainerInset = NSSize(width: 4, height: 6)
        v.isVerticallyResizable = true; v.autoresizingMask = .width; v.textContainer?.widthTracksTextView = true
        box.documentView = v; box.hasVerticalScroller = true; box.autohidesScrollers = false; box.scrollerStyle = .legacy; box.borderType = .lineBorder
        box.translatesAutoresizingMaskIntoConstraints = false; box.widthAnchor.constraint(equalToConstant: 364).isActive = true
        let w = 364 - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) - 20
        let h = (s as NSString).boundingRect(with: NSSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: [.font: v.font!]).height
        box.heightAnchor.constraint(equalToConstant: min(260, ceil(h) + 18)).isActive = true
        box.setAccessibilityLabel("The whole message")
        return box
    }

    private func question(_ q: String, yes: String, detail: String, message: String? = nil, near: CGRect? = nil) -> Bool {
        let done = DispatchSemaphore(value: 0)
        var answer = false, finish: ((Bool) -> Void)?
        DispatchQueue.main.async {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 120), styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
            p.titlebarAppearsTransparent = true; p.level = .statusBar; p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let f: (Bool) -> Void = { [weak p, weak self] ok in
                guard let p, p.isVisible else { return }
                answer = ok; p.orderOut(nil); self?.shown[ObjectIdentifier(p)] = nil; self?.open.removeAll { $0.0 === p }; self?.asking = false; self?.keepClear(); self?.mood(); done.signal()
            }
            finish = f
            let t = NSTextField(wrappingLabelWithString: q); t.font = .systemFont(ofSize: 14, weight: .semibold)
            let d = NSTextField(wrappingLabelWithString: detail); d.font = .systemFont(ofSize: 12); d.textColor = .secondaryLabelColor
            // No key equivalents: a stray Return must never count as consent.
            let no = NSButton(title: "Don’t Allow", target: self, action: #selector(self.answerNo(_:))), ok = NSButton(title: yes, target: self, action: #selector(self.answerYes(_:)))
            let row = NSStackView(views: [no, ok]), all = NSStackView(views: [t, d] + (message.map { [Self.whole($0)] } ?? []) + [row])
            all.orientation = .vertical; all.alignment = .leading; all.spacing = 8
            all.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
            all.setCustomSpacing(14, after: all.arrangedSubviews[all.arrangedSubviews.count - 2])
            t.preferredMaxLayoutWidth = 364; d.preferredMaxLayoutWidth = 364
            t.widthAnchor.constraint(equalToConstant: 364).isActive = true
            p.contentView = all; p.setContentSize(NSSize(width: 400, height: all.fittingSize.height))
            // Read before you allow: for a second only "no" counts.
            ok.isEnabled = false; self.shown[ObjectIdentifier(p)] = nowMs()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause / 1000) { ok.isEnabled = true }
            if Self.testing { p.setFrameOrigin(NSPoint(x: -5000, y: -4000)) }
            else if let near, let at = Spot.beside(Spot.flip(near, top: NSScreen.screens.first?.frame.height ?? 0), p.frame.size, NSScreen.screens.map(\.visibleFrame)) { p.setFrameOrigin(at) }
            else if let s = NSScreen.main?.visibleFrame { p.setFrameOrigin(NSPoint(x: s.maxX - p.frame.width - 16, y: s.maxY - p.frame.height - 12)) }
            self.open.append((p, f)); self.keepClear(); p.orderFrontRegardless()
        }
        if done.wait(timeout: .now() + 60) == .timedOut { DispatchQueue.main.sync { finish?(false) } }
        return answer
    }
    @objc private func answerNo(_ b: NSButton) { open.first { $0.0 === b.window }?.1(false) }
    @objc private func answerYes(_ b: NSButton) {
        guard let w = b.window, let at = shown[ObjectIdentifier(w)], Self.counts(NSApp.currentEvent, after: nowMs() - at) else { return }
        open.first { $0.0 === w }?.1(true)
    }
    private var shown: [ObjectIdentifier: Double] = [:]
    static let pause = 1000.0
    /// Only the person's own mouse click says yes: no key, no other program pressing the button for them, not Perch, and not a click already under way.
    static func counts(_ e: NSEvent?, after ms: Double) -> Bool {
        guard ms >= pause, let e, e.type == .leftMouseUp else { return false }
        return e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Input.mark       // all of Perch's own clicks carry it
    }

    // MARK: panel

    private func buildPanel() {
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: Self.boxWidth, height: 44), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.hidesOnDeactivate = false
        let bg = NSVisualEffectView(); bg.material = .popover; bg.state = .active; bg.wantsLayer = true; bg.layer?.cornerRadius = 14; bg.layer?.masksToBounds = true
        field.placeholderString = "Ask, or say what to do"; field.font = .systemFont(ofSize: 15); field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.delegate = self
        context.isHidden = true; context.font = .systemFont(ofSize: 11); context.textColor = .secondaryLabelColor; context.lineBreakMode = .byTruncatingTail
        output.isEditable = false; output.drawsBackground = false; output.font = .systemFont(ofSize: 13); output.textContainerInset = NSSize(width: 0, height: 4)
        output.isVerticallyResizable = true; output.autoresizingMask = [.width]; output.textContainer?.widthTracksTextView = true; output.textContainer?.lineFragmentPadding = 0
        scroll.documentView = output; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.isHidden = true
        permit.target = self; permit.action = #selector(askScreen); permit.bezelStyle = .push; permit.controlSize = .small; permit.font = .systemFont(ofSize: 11); permit.isHidden = true
        let stack = NSStackView(views: [field, scroll, permit, context])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6; stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 11, right: 14)
        bg.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor), stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor), stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            field.widthAnchor.constraint(equalToConstant: Self.boxWidth - 28), scroll.widthAnchor.constraint(equalToConstant: Self.boxWidth - 28), context.widthAnchor.constraint(lessThanOrEqualToConstant: Self.boxWidth - 28),
        ])
        panel.contentView = bg
    }

    private func resize() {
        output.layoutManager?.ensureLayout(for: output.textContainer!)
        let text = scroll.isHidden ? 0 : min(Self.answerHeight, max(18, (output.layoutManager?.usedRect(for: output.textContainer!).height ?? 0) + 10)) + 6
        let new = 44 + text + (context.isHidden ? 0 : 20) + (permit.isHidden ? 0 : 26), f = panel.frame, v = (panel.screen ?? NSScreen.main)?.visibleFrame ?? f
        // Grows downwards, and up only when it reaches the bottom.
        panel.setFrame(NSRect(x: f.minX, y: Self.testing ? f.maxY - new : max(v.minY + 8, f.maxY - new), width: Self.boxWidth, height: new), display: true)
        output.scrollToEndOfDocument(nil)
    }
    /// The small line under the box, there only when it has something to say.
    private func note(_ s: String) { context.stringValue = s; context.isHidden = s.isEmpty; resize() }

    /// Near the right edge, level with the icon, and out of the middle of the screen.
    private func place(_ v: CGRect) {
        let i = Badge.place(v, badge.height), room = Self.answerHeight + 80
        panel.setFrameTopLeftPoint(NSPoint(x: i.minX - 10 - Self.boxWidth, y: min(v.maxY - 8, max(i.maxY, v.minY + 8 + room))))
    }
    /// The box, ready for typing, with whatever the bubble said.
    private func openBox(keep: Bool = false) {
        if !panel.isVisible {
            place(Badge.pointerScreen()?.visibleFrame ?? .zero)
            if !keep && badge.text.isEmpty && !busy { answer(""); note("") } else {
                resize()       // from where the answer begins, not from its end
                if let m = output.layoutManager, let c = output.textContainer, answerFrom < (output.string as NSString).length { output.scroll(NSPoint(x: 0, y: m.boundingRect(forGlyphRange: NSRange(location: m.glyphIndexForCharacter(at: answerFrom), length: 1), in: c).minY)) }
            }
        }
        badge.dismiss()
        let front = NSWorkspace.shared.frontmostApplication
        if !Self.testing { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }; panel.makeFirstResponder(field)
        agent.warm(); pointAndAsk.warm(); Instant.warm()
        if task == nil && !quick { readScreen(front) }
    }
    private func closeBox() { panel.orderOut(nil); mood() }
    private func answer(_ s: String) { output.string = s; scroll.isHidden = s.isEmpty; resize() }

    /// A short message where the person is looking.
    private func report(_ s: String, bad: Bool = false) {
        note(s); if panel.isVisible { return }
        if bad { if badge.mood == .hidden { badge.show(.idle); badge.leave(.failed) }; badge.say(s) } else { badge.tell(s) }
    }

    // MARK: conversation

    private func setUpEar() {
        ear.emit = { e in
            let at = nowMs()
            DispatchQueue.main.async { [weak self] in self?.heard(e, at) }
        }
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.pointAndAsk.stop(); self?.endTalk(hide: true); self?.ear.stop(); self?.badge.hide() }
        c.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.standby() }
        // An open microphone keeps the whole Mac awake, so let go of it when the display turns off.
        let w = NSWorkspace.shared.notificationCenter
        w.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.endTalk(hide: false); self?.ear.stop() }
        w.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.standby() }
        standby()
    }
    private func hints() -> [String] { ["Perch", "Hey Perch"] + NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName) }

    /// Microphone open, waiting for the name only.
    private var standbys = 0        // self-test: how often it would have opened the microphone to wait for the name
    private func standby() {
        if Self.testing { let c = Config.load(); if c.wake && c.voice != "off" { standbys += 1 }; return }
        let c = Config.load()
        ear.awake = false
        if c.wake && c.voice != "off" && !engine.stopped && !Engine.locked { ear.start(language: c.voice, hints: hints()) } else { ear.stop() }
    }

    private func startTalk(byName: Bool) {
        lastHeard = nowMs()
        if talking { return }
        talking = true; sentScreen = ""; stopSaid = false
        defer { mood() }
        pointer.start()
        if byName {
            NSSound(named: "Pop")?.play()
            agent.warm(); pointAndAsk.warm(); Instant.warm(); readScreen(NSWorkspace.shared.frontmostApplication)
        }
        ear.start(language: Config.load().voice, hints: hints()); ear.awake = true
        field.placeholderString = "Listening…  say “stop listening” to end"
        idleTimer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, !self.busy, nowMs() - self.lastHeard > 45_000 else { return }
            self.endTalk(hide: true)
        }
    }

    private func endTalk(hide: Bool) {
        guard talking else { return }
        talking = false; flow = nil; past = nil; idleTimer?.invalidate(); idleTimer = nil; pointer.stop()
        field.placeholderString = Config.load().wake ? "Say “Perch”, tap ⌥Space, or type" : "Tap ⌥Space to talk, or type"
        if hide { panel.orderOut(nil) }
        mood(); standby()
    }

    private func heard(_ e: Ear.Event, _ at: Double) {
        switch e {
        case .wake: if Config.load().voice != "off" { startTalk(byName: true) }
        case .began: if talking { if flow != nil { past = flow; flow = nil }; sentenceAt = at; stopSaid = false; if task == nil { readScreen(NSWorkspace.shared.frontmostApplication) } }
        case .partial(let t):
            guard talking else { return }
            lastHeard = nowMs(); partial = t; catchWords(t)
            // Acted on here, without waiting for the end of the sentence or for Claude. Only a moment, in case it becomes "stop listening".
            if busy && !stopSaid && Wake.isStop(t) { DispatchQueue.main.asyncAfter(deadline: .now() + (Wake.mayGoOn(t) ? 0.4 : 0)) { [weak self] in
                guard let self, self.talking, self.busy, !self.stopSaid, self.partial == t else { return }
                self.stopSaid = true; self.cutOff = (t, nowMs()); self.halt(); self.ear.cut()
            } }
        case .sentence(let t):
            let f = said(by: t)
            guard talking else { return }
            lastHeard = nowMs(); partial = ""
            // "Stop" was acted on already, and the rest of "stop listening" came after it.
            if nowMs() - cutOff.at < 3000, Wake.farewell(cutOff.word + " " + t) == "" { cutOff.at = 0; endListening(""); return }
            if let rest = Wake.farewell(t) { endListening(rest, f); return }
            if Wake.isStop(t) { if !stopSaid && busy { halt() }; return }
            utter(t, f)
        case .failed(let m): flow = nil; past = nil; report(m, bad: true)
        }
    }

    /// Closes the microphone once what else was asked is on its way. Work goes on, and its answer still shows.
    private func endListening(_ rest: String, _ f: Flow? = nil) {
        if Wake.isStop(rest) { if busy { halt() } } else if !rest.isEmpty { utter(rest, f) }
        if rest.isEmpty { note("Not listening any more"); if !panel.isVisible { badge.tell("Not listening any more", for: 1.2) } }
        endTalk(hide: field.stringValue.isEmpty && !busy)
    }
    /// The first sentence after the key. Later ones come from the ear.
    private func firstHeard(_ t: String) {
        if t.isEmpty { flow = nil; past = nil; return }
        if talking { heard(.sentence(t), nowMs()); return }
        let f = said(by: t)
        if let rest = Wake.farewell(t) { endListening(rest, f) }
        else if Wake.isStop(t) && busy { halt() } else { utter(t, f) }
    }

    /// The words as they come in, on one line: under the box when it is open, else beside the icon.
    private func hear(_ t: String) { if panel.isVisible { note(t) } else { badge.tell(t) } }

    /// Stops the work but not the conversation.
    private func halt() { stops += 1; pointAndAsk.stop(); later = []; if let f = flow, quick || !f.done.isEmpty { f.dropped = true }; engine.interrupt(); if task != nil { agent.interrupt() }; open.forEach { $0.1(false) }; report(talking ? "Stopped. Go on…" : "Stopped"); if featherOn && feather.state != .hidden { feather.fail("Stopped") } }

    /// Something was said or typed: a new task, or more about the one that is running.
    private func utter(_ text: String, _ f: Flow? = nil) {
        // The box makes room at once and gives the keyboard back; it opens again only when asked.
        panel.orderOut(nil); badge.dismiss(); pointAndAsk.stop()
        if quick { later.append((text, f)); return }
        if task == nil {
            if speaking || f != nil, sentence(f ?? Flow(), text) { return }
            let front = NSWorkspace.shared.frontmostApplication, id = pretend ?? front?.bundleIdentifier ?? ""
            let last = lastScroll.flatMap { nowMs() - $0.at < 15_000 && $0.app == id ? $0.command : nil }
            if let c = Instant.match(text, browser: Policy.isBrowser(id), last: last) { instant(c, text, id); return }
            if Sight.asks(text) { look(front, text); return }
            if stale { reread(front, then: text); return }
        } else if Sight.asks(text) { look(NSWorkspace.shared.frontmostApplication, text, did: f?.told); return }
        tell(text, did: f?.told)
    }

    /// A question about what is on screen: the window goes with it, read and pictured now, so that Claude need not ask for it.
    private var overBox = false, pointerAt: () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero }
    private func look(_ front: NSRunningApplication?, _ text: String, did: String? = nil) {
        // Pointing: during the sentence or just before it; while the key is held, by moving the pointer at all.
        let since = nowMs(), pair = pointAndAsk.on, own = overBox; overBox = false
        let now = pointerAt(), pointed = talking ? pointer.place(since: sentenceAt - 2000) : pressSpot.flatMap { hypot(now.x - $0.x, now.y - $0.y) > 5 ? now : nil }
        // In point and ask the pointer always says which window and what in it, unless it is on Perch's own box.
        let spot = pair && !own ? pointed ?? now : nil, at = pair ? spot : pointed
        pressSpot = nil; quick = true; note("You: \(text)"); mood()
        let stopped = stops, pid = front?.processIdentifier
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self else { return }
            let s = self.engine.see(pid, at: at, pointAndAsk: pair, spot: spot)
            DispatchQueue.main.async {
                self.quick = false; defer { self.mood() }
                if self.stops == stopped {
                    self.stale = false; self.screenApp = s.app ?? front?.localizedName; self.screen = s.text; self.screenSeen = s.seen
                    if pair { self.pointAndAsk.answer(text, s, since: since) }
                    self.tell(text, s, did: did)
                    if s.jpeg != nil { self.badge.picture(of: s.app ?? "the window") } else if !s.permit, let t = s.told { self.badge.tell(t) }
                }
                self.drain()
            }
        }
    }

    /// Runs off the main thread, because approvals and keyboard lookups need it free.
    private func instant(_ c: Instant.Command, _ text: String, _ id: String) {
        quick = true; answer(""); note("\(text)…"); mood()
        let since = engine.stops, stopped = stops
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self else { return }
            let (o, ok) = self.engine.run("act", ["app": id, "steps": c.steps, "since": since])
            DispatchQueue.main.async {
                self.quick = false; self.control = nil; self.acting = false; self.asking = false; self.stale = true; self.screen = nil; self.sentScreen = ""; self.lastHeard = nowMs()
                if self.stops != stopped { self.mood(); self.drain(); return }           // "Stopped" is already on screen
                // This app has no such command: nothing was done, so let Claude find a way.
                if o.fail?.unresolved == true { self.reread(NSWorkspace.shared.frontmostApplication, then: text); return }
                if ok && c.scroll { self.lastScroll = (c, nowMs(), id) }
                let said = ok ? c.said : "Not done: " + (o.fail?.msg ?? o.text)
                self.note(said); if !ok { self.answer(said) }
                if !self.panel.isVisible { if ok { self.badge.tell(said, for: 1.6) } else { self.badge.say(said) } }
                self.mood(); if !ok && !self.talking { self.badge.leave(.failed) }
                self.drain()
            }
        }
    }
    private func drain() { while !quick, !later.isEmpty { let n = later.removeFirst(); utter(n.text, n.flow) }; if let flow { advance(flow) } }

    // MARK: acting while the person speaks

    /// The words so far.
    private func catchWords(_ t: String) {
        guard speaking else { hear(t); return }
        if flow == nil { flow = Flow(); Instant.warm() }
        flow!.hear(t, nowMs()); hear(flow!.line); advance(flow!)
    }
    /// Whose final words these are: a new sentence can begin before the last one is written out in full.
    private func said(by t: String) -> Flow? {
        defer { past = nil }
        if let p = past, p.fits(t) { return p }
        defer { flow = nil }
        return flow
    }
    private var frontId: String { pretend ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
    private func recent(_ id: String) -> Instant.Command? { lastScroll.flatMap { nowMs() - $0.at < 15_000 && $0.app == id ? $0.command : nil } }

    /// Runs the next phrase if it may run by now, else comes back when it might. Never while Claude works: then all that is said belongs to the task.
    private func advance(_ f: Flow) {
        guard flow === f, !busy, !engine.stopped else { return }
        let id = frontId
        switch f.due(nowMs(), browser: Policy.isBrowser(id), last: recent(id)) {
        case .nothing: break
        case .wait(let ms): DispatchQueue.main.asyncAfter(deadline: .now() + (ms + 5) / 1000) { [weak self, weak f] in if let f { self?.advance(f) } }
        case .run(let c, let text): run(c, text, id, f)
        }
    }
    /// The sentence is over. False: nothing in it is for here, so it goes the usual way.
    private func sentence(_ f: Flow, _ text: String) -> Bool {
        f.close(text)
        if let first = f.done.first {
            leads.append(String(format: "First action %.1f s before the sentence was complete (%d early)", (nowMs() - first.at) / 1000, f.done.count)); if leads.count > 8 { leads.removeFirst() }
            if status != nil { buildMenu() }
        } else if !f.matters || Instant.match(text, browser: Policy.isBrowser(frontId)) != nil { return false }
        return go(f)
    }
    private func go(_ f: Flow) -> Bool {
        if f.dropped { report("Stopped"); return true }
        let id = frontId
        switch f.next(browser: Policy.isBrowser(id), last: recent(id)) {
        case .run(let c, let text): run(c, text, id, f)
        case .finished: note(f.summary); if !panel.isVisible { badge.tell("✓ " + f.summary, for: 1.6) }
        case .failed(let m):
            let said = (f.done.isEmpty ? "" : f.summary + ". ") + "Not done: " + m
            note(said); answer(said); if !panel.isVisible { badge.say(said) }; if !talking { badge.leave(.failed) }
        case .ask:
            guard let did = f.told else { return false }
            let front = NSWorkspace.shared.frontmostApplication
            if Sight.asks(f.heard) { look(front, f.heard, did: did) } else if stale || screen == nil { reread(front, then: f.heard, did: did) } else { tell(f.heard, did: did) }
        }
        return true
    }
    /// One phrase, through the engine like everything else. Before the sentence is over it may not raise a question.
    private func run(_ c: Instant.Command, _ text: String, _ id: String, _ f: Flow) {
        quick = true; if f.done.isEmpty { answer("") }; mood()
        let since = engine.stops, stopped = stops, args: [String: Any] = ["app": id, "steps": c.steps, "since": since, "unasked": !f.over], perform = perform
        let alone = task == nil; if alone { engine.wished(text, new: true) }         // an instant command is a request like any other
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let (o, ok) = perform(args); if alone { self?.engine.granted() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.quick = false; self.control = nil; self.acting = false; self.asking = false; self.stale = true; self.screen = nil; self.sentScreen = ""; self.lastHeard = nowMs()
                defer { self.mood(); self.drain() }
                if self.stops != stopped { f.dropped = true; return }           // "Stopped" is already on screen
                if ok { f.did(text, c, nowMs()); if c.scroll { self.lastScroll = (c, nowMs(), id) } } else { f.failed(o.fail?.msg ?? o.text, unresolved: o.fail?.unresolved == true) }
                if f.over { _ = self.go(f); return }
                self.hear(f.line)
                if ok { self.readScreen(NSWorkspace.shared.frontmostApplication) }       // so that Claude has it the moment the sentence ends
            }
        }
    }

    /// Something moved since the screen was read, so read it again before Claude gets the request.
    private func reread(_ front: NSRunningApplication?, then text: String, did: String? = nil) {
        quick = true; note("You: \(text)"); mood()
        let stopped = stops, args: [String: Any] = front?.bundleIdentifier.map { ["app": $0] } ?? [:]
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self else { return }
            let (o, ok) = self.engine.run("look", args)
            DispatchQueue.main.async {
                self.quick = false; defer { self.mood() }
                if self.stops == stopped { self.stale = false; self.screenApp = front?.localizedName; self.screen = ok ? o.text : nil; self.screenSeen = o.seen; self.tell(text, did: did) }
                self.drain()
            }
        }
    }

    private func tell(_ text: String, _ sight: Sight? = nil, did: String? = nil) {
        if task == nil { setLive(); took = false; engine.lastShot = nil }
        engine.wished(text, new: task == nil)
        let shown = talking ? pointer.collect(sentence: sentenceAt) : (nil, false)
        // The screen again only when it is a different window or the person changed something in it.
        let head = (screen ?? "").split(separator: "\n").first.map { $0.split(separator: "[").first.map(String.init) ?? "" } ?? ""
        let fresh = sight != nil || !talking || head != sentScreen || shown.1
        var m = Ask(text: text, screen: fresh ? screen : nil, app: screenApp, shown: shown.0)
        if live.on { (m.screen, m.app) = live.follow.message(screen, screen == nil ? nil : screenSeen, app: screenApp) }       // only what Claude has not seen
        m.sight = sight?.note; m.picture = sight?.jpeg; m.did = did
        if sight != nil || task == nil { plea = sight?.permit == true ? sight?.told : nil; permit.isHidden = plea == nil; if task != nil { resize() } }
        if screen != nil { sentScreen = head }
        screen = nil
        note("You: \(text)")
        if task != nil {
            // It ended this very moment: a request of its own then, with the screen as it is by that time.
            if !agent.say(m) { live.follow.forget(); later.append((text, nil)) }
            return
        }
        answer(""); answerFrom = 0
        defer { mood() }
        task = Task { [agent, ask = m] in
            await agent.send(ask) { e in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    switch e {
                    case .text(let t):
                        let t = self.output.string.isEmpty || self.output.string.hasSuffix("\n") ? String(t.drop { $0 == "\n" }) : t
                        self.output.textStorage?.append(NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]))
                        if !self.output.string.isEmpty { self.scroll.isHidden = false }; self.resize()
                    case .step(let s): self.note(s); self.answerFrom = (self.output.string as NSString).length
                    case .done: self.finished(nil); if self.featherOn { self.feather.finish() }
                    case .failed(let m): self.finished(m); if self.featherOn && self.feather.state != .hidden { self.feather.fail(m.hasPrefix("Stopped") ? "Stopped" : "That did not work") }
                    }
                }
            }
        }
    }
    private func finished(_ problem: String?) {
        task = nil; control = nil; acting = false; asking = false; lastHeard = nowMs(); stale = true; engine.granted()
        let halted = problem?.hasPrefix("Stopped") == true
        note(problem ?? (talking ? "Done  ·  still listening" : "Done  ·  esc to close"))
        if let problem, output.string.isEmpty, !halted { answer(problem) }
        mood()
        if !panel.isVisible {
            // The bubble has what was said after the last step; the box has it all.
            let last = (output.string as NSString).substring(from: min(answerFrom, (output.string as NSString).length)).trimmingCharacters(in: .whitespacesAndNewlines), all = last.isEmpty ? output.string.trimmingCharacters(in: .whitespacesAndNewlines) : last
            var offer: (text: String, button: String, go: () -> Void)?
            if let u = engine.lastShot { offer = ("Saved in \(u.deletingLastPathComponent().lastPathComponent)", "Show in Finder", { [weak self] in self?.showShot() }) }
            if let plea { offer = (plea, "Open System Settings…", { [weak self] in self?.askScreen() }) }
            if halted { badge.tell(took ? "The mouse is yours. What next?" : "Stopped", for: took ? 4 : 1.6) } else if let problem { badge.say(problem) } else if all.isEmpty && offer == nil { badge.tell("Done", for: 1.6) } else { badge.say(all.isEmpty ? "Done" : all, offer: offer) }
        }
        if problem != nil && !talking { badge.leave(halted ? .idle : .failed) }
        setLive(); if live.on && status != nil { buildMenu() }
        drain()
    }

    // MARK: key

    /// ⌥Space went down. The panel opens and listens at once: hold for one request, tap for a conversation.
    @objc private func ask() {
        pressedAt = nowMs(); pointAndAsk.stop()
        if talking { pressedAt = 0; if !panel.isVisible { badge.tell("Not listening any more", for: 1.2) }; endTalk(hide: false); note(panel.isVisible ? "Not listening any more" : ""); return }
        if voice.listening { voice.finish(); return }
        let cfg = Config.load()
        if cfg.voice == "off" { if panel.isVisible && panel.isKeyWindow { closeBox() } else { openBox() }; return }
        // Something half written stays in sight; otherwise only the icon shows.
        if field.stringValue.isEmpty { panel.orderOut(nil) }
        agent.warm(); pointAndAsk.warm(); Instant.warm(); pressSpot = CGEvent(source: nil)?.location
        listen(cfg.voice)
        if !busy { readScreen(NSWorkspace.shared.frontmostApplication) }
    }

    private func released() {
        guard pressedAt > 0, Config.load().voice != "off" else { return }
        if nowMs() - pressedAt > 400 { if voice.listening { voice.finish() } } else { sentenceAt = pressedAt; startTalk(byName: false) }
        pressedAt = 0
    }

    /// The first sentence after a key press. In a conversation the ear takes over from there.
    private func listen(_ language: String) {
        field.placeholderString = "Listening…"
        ear.muted = true; hearing = true; badge.dismiss(); mood(); catchEscape(true)
        voice.start(language: language, hints: hints()) { e in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if case .text(let t) = e { self.catchWords(t); self.lastHeard = nowMs(); return }
                self.ear.muted = false; self.heardOut()
                if !self.talking { self.field.placeholderString = "Tap ⌥Space to talk, or type" }
                switch e {
                case .finished(let t):
                    self.firstHeard(t)
                case .failed(let m): self.report(m, bad: true)
                case .text: break
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Space)) && self.voice.listening { self.voice.hold() }
        }
    }

    private func heardOut() { hearing = false; catchEscape(false); mood() }
    /// During one spoken request Esc gives it up, wherever the keyboard is. At any other time Esc belongs to the app in front.
    private func catchEscape(_ on: Bool) {
        if let e = escape { UnregisterEventHotKey(e); escape = nil }
        if on && !Self.testing { RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x50524348, id: 3), GetApplicationEventTarget(), 0, &escape) }
    }
    private func giveUp() { flow = nil; past = nil; voice.cancel(); ear.muted = false; hearing = false; catchEscape(false); if talking { endTalk(hide: false) }; badge.hide(); mood() }

    /// Typing takes over from talking.
    func controlTextDidChange(_: Notification) { if voice.listening { voice.cancel(); ear.muted = false; heardOut(); field.placeholderString = "Tap ⌥Space to talk, or type" } }

    /// Reads the screen while the person talks, so the first request already has it.
    private func readScreen(_ front: NSRunningApplication?) {
        screenApp = front?.localizedName; screen = nil
        if !AXIsProcessTrusted() { report("Turn on Accessibility for Perch in the menu bar first", bad: true) }
        let name = screenApp, args: [String: Any] = front?.bundleIdentifier.map { ["app": $0] } ?? [:]
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self else { return }
            let (o, ok) = self.engine.run("look", args)
            DispatchQueue.main.async {
                guard self.screenApp == name, self.task == nil, !self.quick else { return }
                self.screen = ok ? o.text : nil; self.screenSeen = o.seen; self.stale = false
                if !ok && self.panel.isVisible { self.note(o.text) }
            }
        }
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) { if hearing { giveUp() }; pointAndAsk.stop(); if quick { halt() }; endTalk(hide: true); task?.cancel(); closeBox(); return true }
        if s == #selector(NSResponder.insertNewline(_:)) { if voice.listening { voice.finish() } else { submit() }; return true }
        return false
    }

    private func submit() {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        field.stringValue = ""; pressSpot = nil; overBox = panel.isVisible && panel.frame.contains(NSEvent.mouseLocation); utter(q); overBox = false
    }

    // MARK: hotkeys (Carbon: needs no permission, sees no other keys)

    private func registerHotkeys() {
        let spec = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetApplicationEventTarget(), { _, e, ctx in
            var id = EventHotKeyID()
            GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let me = Unmanaged<AppDelegate>.fromOpaque(ctx!).takeUnretainedValue()
            let down = GetEventKind(e) == UInt32(kEventHotKeyPressed)
            if id.id == 1 { if down { me.ask() } else { me.released() } } else if id.id == 3 { if down { me.giveUp() } } else if id.id == 4 { me.voiceKey(down: down) } else if down { me.stopAll() }
            return noErr
        }, 2, spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        for (n, code, mods) in [(UInt32(1), kVK_Space, optionKey), (2, kVK_Escape, controlKey | optionKey)] {
            var ref: EventHotKeyRef?
            let st = RegisterEventHotKey(UInt32(code), UInt32(mods), EventHotKeyID(signature: 0x50524348, id: n), GetApplicationEventTarget(), 0, &ref)
            if st != noErr { NSLog("Perch: hotkey \(n) is taken (\(st))") }
            hotkeys.append(ref)
        }
        for (keys, code, mods) in [("⌥⇧Space", kVK_Space, optionKey | shiftKey), ("⌃⌥V", kVK_ANSI_V, controlKey | optionKey)] where voiceKeys.isEmpty {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(code), UInt32(mods), EventHotKeyID(signature: 0x50524348, id: 4), GetApplicationEventTarget(), 0, &ref) == noErr { voiceKeys = keys; hotkeys.append(ref) }
        }
        NSLog("Perch: voice shortcut \(voiceKeys.isEmpty ? "none, both are taken" : voiceKeys); Accessibility \(AXIsProcessTrusted() ? "on" : "off"); voice \(Config.load().voice)")
    }
}
