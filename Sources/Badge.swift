import AppKit

/// Perch while it listens, thinks and acts: a small round icon at the right edge, with one line of what it hears or does, or a bubble with what it says.
/// It never takes the keyboard. Click it for the box; drag it up or down; while it works, a stop button shows under the pointer.
final class Badge: NSObject {
    enum Mood: Equatable { case hidden, idle, listening, thinking, working, asking, done, failed }
    static let size: CGFloat = 44, glow: CGFloat = 8, bubbleWidth: CGFloat = 300, bubbleHeight: CGFloat = 210

    private(set) var mood = Mood.hidden
    var clicked: () -> Void = {}, halted: () -> Void = {}
    /// Self-test: everything but showing the windows.
    var unseen = false
    var still: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    let icon: NSPanel, bubble: NSPanel, line: NSPanel
    private let plea = NSTextField(wrappingLabelWithString: ""), go = NSButton(title: "", target: nil, action: nil)
    private var going: (() -> Void)?
    private let face = Face(), words = NSTextField(labelWithString: ""), said = NSTextField(wrappingLabelWithString: "")
    private var link: CADisplayLink?, since = 0.0, sway: CGFloat = 0, area = CGRect.zero, until = Double.infinity, lineUntil = 0.0, timer: Timer?
    private(set) var leaving = false
    /// Screen areas to keep free: the control in use, and a question.
    var avoid: [CGRect] = [] { didSet { if avoid != oldValue { arrange() } } }
    /// Voice was just turned on or off: a microphone on the icon for a moment, whatever else it shows.
    private(set) var voiceSign: Bool?
    private var signUntil = 0.0
    private let mic = CALayer()
    private static let mics = [true: symbol("mic.fill"), false: symbol("mic.slash.fill")]
    private static func symbol(_ n: String) -> CGImage? {
        let c = NSImage.SymbolConfiguration(pointSize: 40, weight: .bold).applying(.init(paletteColors: [plum]))
        return NSImage(systemSymbolName: n, accessibilityDescription: nil)?.withSymbolConfiguration(c)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    func voice(_ on: Bool) {
        if mood == .hidden { show(.idle); leave(.idle) }
        voiceSign = on; signUntil = CACurrentMediaTime() + 1.8; lineUntil = max(lineUntil, signUntil)
        // An answer that is still being read stays.
        if text.isEmpty { tell(on ? "Voice on" : "Voice off", for: 1.8) }
        tick(CACurrentMediaTime())
    }
    var signShows: Bool { voiceSign != nil }
    /// A picture was just taken: a camera on the icon for a moment.
    private var cameraUntil = 0.0
    private static let camera = symbol("camera.fill")
    func picture(of app: String) { cameraUntil = CACurrentMediaTime() + 2.5; tell("Took a picture of \(app)", for: 2.5); tick(CACurrentMediaTime()) }
    var cameraShows: Bool { mood != .hidden && CACurrentMediaTime() < cameraUntil }
    /// The mouse is Perch's: a hand on the icon for as long as it lasts.
    private static let hand = symbol("hand.draw.fill")
    private(set) var handShows = false
    func mouse(_ on: Bool) {
        if on == handShows { return }
        handShows = on; if on { tell("Using the mouse. Move it to take over.", for: 6) }; tick(CACurrentMediaTime())
    }
    var over = false { didSet { tick(CACurrentMediaTime()) } }
    private let halt = CALayer(), haltMark = CALayer()
    private let disc = CALayer(), ring = CAShapeLayer(), bird = CALayer(), dots = (0..<3).map { _ in CALayer() }, mark = CATextLayer(), markBack = CALayer()

    // MARK: where

    /// `height`: 0 at the bottom of the edge, 1 at the top.
    static func place(_ v: CGRect, _ height: Double) -> CGRect {
        CGRect(x: v.maxX - size - 8, y: v.minY + 8 + (v.height - size - 16) * CGFloat(min(max(height, 0), 1)), width: size, height: size)
    }
    /// To the left of the icon, level with it, whole on the screen.
    static func beside(_ icon: CGRect, _ z: CGSize, _ v: CGRect) -> CGRect {
        CGRect(x: icon.minX - 10 - z.width, y: min(max(icon.midY - z.height / 2, v.minY + 8), v.maxY - 8 - z.height), width: z.width, height: z.height)
    }
    /// The free place nearest to `home`, for the icon and what stands beside it. Nil when there is none.
    static func free(_ v: CGRect, home: Double, now: CGRect?, side: CGSize?, avoid: [CGRect]) -> CGRect? {
        func ok(_ r: CGRect) -> Bool {
            let near = side.map { beside(r, $0, v) }
            return !avoid.contains { let a = $0.insetBy(dx: -6, dy: -6); return a.intersects(r) || near?.intersects(a) == true }
        }
        if let now, ok(now) { return now }
        let want = place(v, home), low = v.minY + 8, high = v.maxY - 8 - size
        for d in stride(from: CGFloat(0), through: high - low, by: 6) { for y in [want.minY + d, want.minY - d] where y >= low && y <= high {
            let r = CGRect(x: want.minX, y: y, width: size, height: size); if ok(r) { return r }
        } }
        return nil
    }
    /// Time to read it: about 17 characters a second, and never less than 3.5 s.
    static func stay(_ s: String) -> Double { min(25, max(3.5, 1.5 + Double(s.count) * 0.06)) }
    var height: Double {
        get { UserDefaults.standard.object(forKey: "iconHeight") as? Double ?? 0.5 }
        set { if !unseen { UserDefaults.standard.set(newValue, forKey: "iconHeight") } }
    }
    static func pointerScreen() -> NSScreen? { NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main }
    var frame: CGRect { icon.frame.insetBy(dx: Self.glow, dy: Self.glow) }

    // MARK: building

    final class Quiet: NSPanel { override var canBecomeKey: Bool { false }; override var canBecomeMain: Bool { false } }
    /// Clicks and drags. The first click counts, though Perch is never the active app.
    final class Face: NSView {
        var tap: (CGPoint) -> Void = { _ in }, hover: (Bool) -> Void = { _ in }, drag: (CGFloat) -> Void = { _ in }, drop: () -> Void = {}, sharpen: () -> Void = {}, step: () -> Void = {}
        private var from = CGPoint.zero, pressed = CGPoint.zero, moved = false
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { NSPointInRect(convert(p, from: superview), bounds) ? self : nil }
        override func mouseDown(with e: NSEvent) { from = NSEvent.mouseLocation; pressed = convert(e.locationInWindow, from: nil); moved = false }
        override func mouseDragged(with _: NSEvent) {
            let p = NSEvent.mouseLocation
            if !moved && abs(p.y - from.y) < 4 { return }
            moved = true; drag(p.y - from.y); from = p
        }
        override func mouseUp(with _: NSEvent) { if moved { drop() } else { tap(pressed) } }
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        }
        override func mouseEntered(with _: NSEvent) { hover(true) }
        override func mouseExited(with _: NSEvent) { hover(false) }
        override func viewDidChangeBackingProperties() { sharpen() }
        @objc func tick() { step() }
    }

    private static func panel(_ size: CGSize) -> NSPanel {
        let p = Quiet(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.level = .statusBar; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }
    private static let plum = NSColor(srgbRed: 0.16, green: 0.09, blue: 0.12, alpha: 0.95)
    private static func color(_ m: Mood) -> CGColor {
        switch m {
        case .asking: return CGColor(srgbRed: 1, green: 0.58, blue: 0.1, alpha: 1)
        case .done: return CGColor(srgbRed: 0.42, green: 0.8, blue: 0.45, alpha: 1)
        case .failed: return CGColor(srgbRed: 0.95, green: 0.36, blue: 0.33, alpha: 1)
        default: return CGColor(srgbRed: 0.89, green: 0.72, blue: 0.4, alpha: 1)
        }
    }

    override init() {
        let full = Self.size + 2 * Self.glow
        icon = Self.panel(CGSize(width: full, height: full)); bubble = Self.panel(CGSize(width: Self.bubbleWidth, height: 60)); line = Self.panel(CGSize(width: 200, height: 26))
        super.init()
        face.frame = CGRect(x: 0, y: 0, width: full, height: full); face.wantsLayer = true; icon.contentView = face
        let c = CGPoint(x: full / 2, y: full / 2), root = face.layer!
        disc.frame = CGRect(x: Self.glow, y: Self.glow, width: Self.size, height: Self.size); disc.cornerRadius = Self.size / 2; disc.backgroundColor = Self.plum.cgColor
        disc.shadowOpacity = 0.35; disc.shadowRadius = 3; disc.shadowOffset = CGSize(width: 0, height: -1); disc.borderWidth = 0.5; disc.borderColor = CGColor(gray: 1, alpha: 0.3)
        ring.frame = CGRect(origin: .zero, size: CGSize(width: full, height: full)); ring.path = CGPath(ellipseIn: CGRect(x: Self.glow + 2, y: Self.glow + 2, width: Self.size - 4, height: Self.size - 4), transform: nil)
        ring.fillColor = nil; ring.lineCap = .round
        Feather.draw(in: bird, size: 28); bird.shadowOpacity = 0
        for d in dots { d.bounds = CGRect(x: 0, y: 0, width: 4.5, height: 4.5); d.cornerRadius = 2.25; d.backgroundColor = .white }
        markBack.bounds = CGRect(x: 0, y: 0, width: 17, height: 17); markBack.cornerRadius = 8.5; markBack.position = CGPoint(x: c.x - 15, y: c.y + 15); markBack.borderWidth = 1.5; markBack.borderColor = Self.plum.cgColor
        mark.bounds = markBack.bounds; mark.position = CGPoint(x: 8.5, y: 7.2); mark.fontSize = 12; mark.font = NSFont.systemFont(ofSize: 12, weight: .heavy); mark.alignmentMode = .center; mark.foregroundColor = Self.plum.cgColor
        markBack.addSublayer(mark); mic.frame = CGRect(x: 2.5, y: 2.5, width: 12, height: 12); mic.contentsGravity = .resizeAspect; markBack.addSublayer(mic)
        halt.bounds = CGRect(x: 0, y: 0, width: 22, height: 22); halt.cornerRadius = 11; halt.position = CGPoint(x: c.x - 16, y: c.y - 16); halt.backgroundColor = Self.color(.failed); halt.borderWidth = 1.5; halt.borderColor = .white
        haltMark.frame = CGRect(x: 7, y: 7, width: 8, height: 8); haltMark.cornerRadius = 1.5; haltMark.backgroundColor = .white; halt.addSublayer(haltMark)
        for l in [disc, ring, bird] + dots + [markBack, halt] { root.addSublayer(l) }
        face.sharpen = { [weak self] in self?.sharpen() }; face.step = { [weak self] in self?.tick(CACurrentMediaTime()) }
        face.tap = { [weak self] p in self?.press(p) }; face.hover = { [weak self] on in self?.over = on }
        face.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Stop") { [weak self] in guard let self, self.works else { return false }; self.halted(); return true }])
        face.drag = { [weak self] dy in self?.slide(dy) }
        face.drop = { [weak self] in guard let self else { return }; self.height = Double((self.frame.minY - self.area.minY - 8) / (self.area.height - Self.size - 16)) }
        face.setAccessibilityElement(true); face.setAccessibilityRole(.button); face.setAccessibilityLabel("Perch")

        func back(_ p: NSPanel, _ radius: CGFloat, _ label: NSTextField, _ font: NSFont) {
            let v = Face(); v.wantsLayer = true; v.layer!.backgroundColor = Self.plum.cgColor; v.layer!.cornerRadius = radius; v.layer!.borderWidth = 0.5; v.layer!.borderColor = CGColor(gray: 1, alpha: 0.3)
            label.font = font; label.textColor = .white; v.addSubview(label); p.contentView = v; p.hasShadow = true
            v.tap = { [weak self] _ in self?.clicked() }
        }
        back(bubble, 12, said, .systemFont(ofSize: 13)); back(line, 13, words, .systemFont(ofSize: 12, weight: .medium))
        plea.font = .systemFont(ofSize: 12); plea.textColor = NSColor(white: 1, alpha: 0.75); go.bezelStyle = .push; go.controlSize = .small; go.font = .systemFont(ofSize: 11); go.target = self; go.action = #selector(goOn)
        go.appearance = NSAppearance(named: .darkAqua); plea.isHidden = true; go.isHidden = true; bubble.contentView!.addSubview(plea); bubble.contentView!.addSubview(go)
        (bubble.contentView as! Face).tap = { [weak self] p in guard let self else { return }; if !self.go.isHidden && self.go.frame.insetBy(dx: -4, dy: -4).contains(p) { self.goOn() } else { self.clicked() } }
        said.maximumNumberOfLines = 11; said.cell?.truncatesLastVisibleLine = true; words.lineBreakMode = .byTruncatingHead
        sharpen()
    }
    private func sharpen() { func all(_ l: CALayer) { l.contentsScale = icon.backingScaleFactor; l.sublayers?.forEach(all) }; face.layer.map(all) }
    private func slide(_ dy: CGFloat) {
        let r = Self.place(area, Double((frame.minY + dy - area.minY - 8) / (area.height - Self.size - 16)))
        icon.setFrameOrigin(CGPoint(x: r.minX - Self.glow, y: r.minY - Self.glow))
        follow()
    }
    private func follow() { for p in [bubble, line] { p.setFrameOrigin(Self.beside(frame, p.frame.size, area).origin) } }
    /// Out of the way of `avoid`; when only the icon fits, what is beside it goes. What fills the whole edge cannot be avoided.
    private func arrange() {
        guard mood != .hidden else { return }
        let side = !text.isEmpty ? bubble.frame.size : !heard.isEmpty ? line.frame.size : nil
        var r = Self.free(area, home: height, now: frame, side: side, avoid: avoid)
        if r == nil, side != nil { r = Self.free(area, home: height, now: frame, side: nil, avoid: avoid); if r != nil { dismiss(); words.stringValue = ""; line.orderOut(nil) } }
        if let r { icon.setFrameOrigin(CGPoint(x: r.minX - Self.glow, y: r.minY - Self.glow)) }
        follow()
    }
    /// Working, so there is something to stop.
    var works: Bool { [.thinking, .working, .asking].contains(mood) }
    var stopShows: Bool { works && over }
    /// A click in the icon's own coordinates.
    func press(_ p: CGPoint) { if stopShows && hypot(p.x - halt.position.x, p.y - halt.position.y) <= 13 { halted() } else { clicked() } }
    var stopSpot: CGPoint { halt.position }

    // MARK: showing

    func show(_ m: Mood, on visible: CGRect? = nil) {
        leaving = false
        if mood == .hidden {
            area = visible ?? Self.pointerScreen()?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 860)
            let r = Self.place(area, height); icon.setFrameOrigin(CGPoint(x: r.minX - Self.glow, y: r.minY - Self.glow))
        }
        set(m); arrange()
        if unseen { return }
        if !icon.isVisible { icon.alphaValue = 1; icon.orderFrontRegardless() }
        if link == nil { link = face.displayLink(target: face, selector: #selector(Face.tick)); link?.preferredFrameRateRange = .init(minimum: 15, maximum: 60, preferred: 30); link?.add(to: .main, forMode: .common) }
        if timer == nil { timer = .scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.watch(CACurrentMediaTime(), NSEvent.mouseLocation) } }
    }
    private func set(_ m: Mood) {
        if m == mood { return }
        mood = m; since = CACurrentMediaTime()
        face.setAccessibilityLabel(m == .asking ? "Perch needs you" : m == .idle ? "Perch" : "Perch, \(m)")
        tick(since)
    }
    /// The work is over: it goes once everything is read.
    func leave(_ last: Mood = .done) { guard mood != .hidden else { return }; if mood != last { set(last) }; leaving = true; lineUntil = max(lineUntil, CACurrentMediaTime() + 1) }
    func hide() {
        mood = .hidden; leaving = false; until = .infinity; avoid = []; over = false; voiceSign = nil
        link?.invalidate(); link = nil; timer?.invalidate(); timer = nil
        [icon, bubble, line].forEach { $0.orderOut(nil) }; text = ""; said.stringValue = ""; words.stringValue = ""
    }
    private(set) var text = ""
    var heard: String { words.stringValue }

    /// One short line: the words as they are heard, or a brief result.
    func tell(_ s: String, for seconds: Double = 4) {
        guard mood != .hidden, !s.isEmpty else { return }
        dismiss()
        words.stringValue = s.split(whereSeparator: \.isNewline).joined(separator: " "); lineUntil = CACurrentMediaTime() + seconds
        let w = min(Self.bubbleWidth, ceil(words.intrinsicContentSize.width) + 30)
        line.setContentSize(CGSize(width: w, height: 26)); arrange(); words.frame = CGRect(x: 12, y: 5, width: w - 20, height: 16)
        if !unseen && !heard.isEmpty { line.alphaValue = 1; line.orderFrontRegardless() }
    }
    @objc private func goOn() { let f = going; dismiss(); f?() }
    /// Self-test: the button under the answer, and a click in its middle.
    var offered: String? { go.isHidden ? nil : plea.stringValue + " [" + go.title + "]" }
    func pressOffer() { (bubble.contentView as! Face).tap(CGPoint(x: go.frame.midX, y: go.frame.midY)) }
    /// An answer. It goes when there was time to read it. `offer`: a sentence and a button below it.
    func say(_ s: String, offer: (text: String, button: String, go: () -> Void)? = nil) {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mood != .hidden, !s.isEmpty, s != "…" else { return }
        words.stringValue = ""; line.orderOut(nil)
        text = s; said.stringValue = s; said.preferredMaxLayoutWidth = Self.bubbleWidth - 28
        let h = min(Self.bubbleHeight - 24, ceil(said.sizeThatFits(CGSize(width: Self.bubbleWidth - 28, height: 1000)).height))
        var low: CGFloat = 12
        plea.isHidden = offer == nil; go.isHidden = offer == nil; going = offer?.go
        if let offer {
            plea.stringValue = offer.text; plea.preferredMaxLayoutWidth = Self.bubbleWidth - 28; go.title = offer.button; go.sizeToFit()
            let t = ceil(plea.sizeThatFits(CGSize(width: Self.bubbleWidth - 28, height: 200)).height)
            go.setFrameOrigin(CGPoint(x: 12, y: 10)); plea.frame = CGRect(x: 14, y: go.frame.maxY + 5, width: Self.bubbleWidth - 28, height: t); low = plea.frame.maxY + 8
        }
        bubble.setContentSize(CGSize(width: Self.bubbleWidth, height: h + 12 + low)); arrange(); said.frame = CGRect(x: 14, y: low, width: Self.bubbleWidth - 28, height: h)
        until = CACurrentMediaTime() + Self.stay(s + (offer.map { $0.text + $0.button } ?? "")) + (offer == nil ? 0 : 4)
        if !unseen && !text.isEmpty { bubble.alphaValue = 1; bubble.orderFrontRegardless() }
    }
    func dismiss() { going = nil; plea.isHidden = true; go.isHidden = true; text = ""; said.stringValue = ""; until = .infinity; bubble.orderOut(nil) }

    private func fade() {
        text = ""; until = .infinity
        if unseen || !bubble.isVisible { bubble.orderOut(nil); return }
        // The words stay in the picture while it fades; a new answer meanwhile keeps the bubble.
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; bubble.animator().alphaValue = 0 }) { [weak self] in if let self, self.text.isEmpty { self.bubble.orderOut(nil) } }
    }
    /// Takes away what has been read; stays while the pointer rests on it.
    func watch(_ now: Double, _ p: CGPoint) {
        if !text.isEmpty { if bubble.frame.contains(p) { until = max(until, now + 1.5) } else if now > until { fade() } }
        if !words.stringValue.isEmpty && now > lineUntil { words.stringValue = ""; line.orderOut(nil) }
        if leaving && text.isEmpty && words.stringValue.isEmpty && now > lineUntil { hide() }
    }

    func tick(_ now: Double) {
        guard mood != .hidden else { return }
        let calm = still(), age = now - since, c = CGPoint(x: Self.size / 2 + Self.glow, y: Self.size / 2 + Self.glow)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let loud = CGFloat(min(1, Feather.level * 14)); sway += (loud - sway) * 0.3
        var angle: CGFloat = 0, rise: CGFloat = 0
        ring.strokeColor = Self.color(mood); ring.strokeStart = 0; ring.strokeEnd = 1; ring.opacity = 1; ring.lineWidth = 2; ring.setAffineTransform(.identity)
        switch mood {
        case .idle: ring.opacity = 0.35
        case .listening: ring.lineWidth = 1.5 + sway * 4; if !calm { angle = sin(age * 2.6) * (0.06 + sway * 0.4) }
        case .thinking: ring.opacity = 0.35; rise = 5
        case .working: ring.lineWidth = 3; ring.strokeEnd = 0.3; if !calm { ring.setAffineTransform(CGAffineTransform(rotationAngle: -age * 4)) }
        case .asking: ring.lineWidth = 3; if !calm { ring.opacity = Float(0.75 + 0.25 * cos(age * 4)) }
        case .done, .failed: ring.lineWidth = 2.5
        case .hidden: break
        }
        bird.position = CGPoint(x: c.x - 11.5, y: c.y - 11.5 + rise); bird.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        for (i, d) in dots.enumerated() {
            d.isHidden = mood != .thinking; d.position = CGPoint(x: c.x + CGFloat(i - 1) * 7.5, y: c.y - 12)
            d.opacity = calm ? 0.9 : Float(0.3 + 0.7 * max(0, sin(age * 5 - Double(i) * 0.9)))
        }
        let sign: String? = mood == .asking ? "?" : mood == .done ? "✓" : mood == .failed ? "!" : nil
        if voiceSign != nil && now > signUntil { voiceSign = nil }
        let voice = mood == .asking ? nil : voiceSign, gray = CGColor(gray: 0.72, alpha: 1)
        let hand = voice == nil && mood != .asking && handShows, cam = hand || (voice == nil && mood != .asking && now < cameraUntil)
        markBack.isHidden = sign == nil && voice == nil && !cam; markBack.backgroundColor = voice == false ? gray : Self.color(voice == true ? .done : mood); mark.string = voice == nil && !cam ? sign ?? "" : ""
        mic.isHidden = voice == nil && !cam; mic.contents = hand ? Self.hand : cam ? Self.camera : voice.flatMap { Self.mics[$0] ?? nil }
        bird.opacity = mood == .idle && voice == false ? 0.45 : 1
        if mood == .idle, let voice { ring.opacity = 1; ring.strokeColor = voice ? Self.color(.done) : gray }
        halt.isHidden = !stopShows
        CATransaction.commit()
    }
}
