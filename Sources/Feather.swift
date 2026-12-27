import AppKit

/// What the engine is about to do, told in passing: it never waits for the feather.
/// `label` names the action and the control only, never what is typed or written in a field.
struct Cue { enum Kind { case work, ask, end }; let kind: Kind; var frame: CGRect? = nil; var label = "" }

/// Where things go. Screen coordinates with y up, unless said otherwise.
enum Spot {
    /// Accessibility counts from the top of the first screen, AppKit from its bottom.
    static func flip(_ r: CGRect, top: CGFloat) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }

    private static func most(_ r: CGRect, _ screens: [CGRect]) -> CGRect? {
        screens.map { $0.intersection(r) }.filter { !$0.isNull && $0.width >= 1 && $0.height >= 1 }.max { $0.width * $0.height < $1.width * $1.height }
    }
    /// The point to mark: the middle of what can be seen, or near the start of a long field, where its text is. Nil when it is on no screen.
    static func tip(on r: CGRect, _ screens: [CGRect]) -> CGPoint? {
        guard let v = most(r, screens) else { return nil }
        return CGPoint(x: v.width > 160 && v.height < 60 ? v.minX + 80 : v.midX, y: v.midY)
    }
    static func screen(for p: CGPoint, _ screens: [CGRect]) -> CGRect {
        func far(_ s: CGRect) -> CGFloat { hypot(max(s.minX - p.x, 0, p.x - s.maxX), max(s.minY - p.y, 0, p.y - s.maxY)) }
        return screens.min { far($0) < far($1) } ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
    /// Mirrors the feather at the right and top edges, and keeps its label on the same screen.
    static func layout(tip: CGPoint, label: CGSize, screen s: CGRect) -> (mirrorX: Bool, mirrorY: Bool, label: CGPoint) {
        let reach = Feather.size + 4, mx = tip.x + reach > s.maxX, my = tip.y + reach > s.maxY
        var y = tip.y - (my ? reach + 4 : 10) - label.height
        if y < s.minY + 4 { y = tip.y + reach }
        return (mx, my, CGPoint(x: min(max(mx ? tip.x - 10 - label.width : tip.x + 10, s.minX + 4), s.maxX - label.width - 4), y: y))
    }
    /// A short arc, quick at the start and soft at the end.
    static func glide(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let t = min(max(t, 0), 1), k = 1 - pow(1 - t, 3), d = hypot(b.x - a.x, b.y - a.y), lift = min(60, d * 0.18)
        let c = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + lift)
        func mix(_ p: CGFloat, _ q: CGFloat, _ r: CGFloat) -> CGFloat { (1 - k) * (1 - k) * p + 2 * k * (1 - k) * q + k * k * r }
        return CGPoint(x: mix(a.x, c.x, b.x), y: mix(a.y, c.y, b.y))
    }
    static func glideTime(_ a: CGPoint, _ b: CGPoint) -> Double { min(0.32, 0.12 + Double(hypot(b.x - a.x, b.y - a.y)) / 4000) }

    /// A place for a question next to a control: whole, on its screen, not over the control. Nil when there is none.
    static func beside(_ control: CGRect, _ size: CGSize, _ screens: [CGRect]) -> CGPoint? {
        guard let v = most(control, screens), let s = screens.first(where: { $0.contains(CGPoint(x: v.midX, y: v.midY)) }) else { return nil }
        let gap: CGFloat = 14, room = s.insetBy(dx: 8, dy: 8)
        func x(_ x: CGFloat) -> CGFloat { min(max(x, room.minX), room.maxX - size.width) }
        func y(_ y: CGFloat) -> CGFloat { min(max(y, room.minY), room.maxY - size.height) }
        // Below first: the feather itself stands above and to the right of its tip.
        return [CGPoint(x: x(v.midX - size.width / 2), y: v.minY - gap - size.height), CGPoint(x: v.minX - gap - size.width, y: y(v.midY - size.height / 2)),
                CGPoint(x: v.maxX + gap + Feather.size, y: y(v.midY - size.height / 2)), CGPoint(x: x(v.midX - size.width / 2), y: v.maxY + gap + Feather.size)]
            .first { room.contains(CGRect(origin: $0, size: size)) && !CGRect(origin: $0, size: size).intersects(control) }
    }
}

/// Perch's companion on screen: a feather whose quill tip marks the spot. Only for looking at; clicks go through it.
final class Feather {
    enum State: Equatable { case hidden, listening, thinking, working(String), asking, done, failed(String) }
    static let size: CGFloat = 44
    /// Loudness of the voice, set by whoever has the microphone.
    static var level: Float = 0

    private(set) var state = State.hidden, tip = CGPoint.zero
    /// What it goes back to when something is finished.
    var talking = false { didSet { if talking != oldValue, [.hidden, .listening, .done].contains(state) { rest() } } }
    /// Where it waits when no control is concerned: by the panel, or else by the pointer.
    var home: () -> CGPoint = { NSEvent.mouseLocation }
    var still: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var screens: () -> [CGRect] = { NSScreen.screens.map(\.frame) }

    let window: NSPanel
    private let body = CALayer(), pill = CALayer(), words = CATextLayer(), dots = (0..<3).map { _ in CALayer() }
    private static let box = CGSize(width: 580, height: 180), font = NSFont.systemFont(ofSize: 12, weight: .medium)
    private var link: CADisplayLink?, from = CGPoint.zero, to = CGPoint.zero, started = 0.0, lasts = 0.0, since = 0.0, turn = 0
    private var sway: CGFloat = 0

    private final class Glass: NSPanel { override var canBecomeKey: Bool { false }; override var canBecomeMain: Bool { false }; override func isAccessibilityElement() -> Bool { false } }
    private final class Pane: NSView {
        weak var owner: Feather?
        override func viewDidChangeBackingProperties() { owner?.sharpen() }
        override func hitTest(_: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
        @objc func tick() { owner?.tick(CACurrentMediaTime()) }
    }

    init() {
        window = Glass(contentRect: CGRect(origin: .zero, size: Self.box), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false; window.ignoresMouseEvents = true
        window.level = .popUpMenu; window.hidesOnDeactivate = false; window.isReleasedWhenClosed = false; window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.setAccessibilityHidden(true)
        let v = Pane(frame: CGRect(origin: .zero, size: Self.box)); v.owner = self; v.wantsLayer = true; window.contentView = v
        Self.draw(in: body); v.layer!.addSublayer(body)
        pill.backgroundColor = NSColor(srgbRed: 0.16, green: 0.09, blue: 0.12, alpha: 0.92).cgColor; pill.cornerRadius = 11; pill.borderWidth = 0.5; pill.borderColor = NSColor(white: 1, alpha: 0.35).cgColor
        words.font = Self.font; words.fontSize = 12; words.foregroundColor = NSColor.white.cgColor; words.truncationMode = .end
        pill.addSublayer(words)
        for (i, d) in dots.enumerated() { d.backgroundColor = NSColor.white.cgColor; d.cornerRadius = 2.5; d.frame = CGRect(x: 10 + CGFloat(i) * 9, y: 8.5, width: 5, height: 5); pill.addSublayer(d) }
        v.layer!.addSublayer(pill)
        sharpen()
    }

    /// The 80 x 80 drawing, tip at the layer's origin.
    static func draw(in body: CALayer, size: CGFloat = size) {
        let k = size / 80, m = CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: -7 * k, ty: 73 * k)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func vane(_ inner: (CGMutablePath) -> Void) -> CGPath {
            let c = CGMutablePath(); c.move(to: p(18, 60), transform: m); inner(c)
            c.addCurve(to: p(58, 42), control1: p(74, 22), control2: p(68, 34), transform: m)
            c.addLine(to: p(50, 41), transform: m); c.addLine(to: p(54, 46), transform: m)
            c.addCurve(to: p(18, 60), control1: p(44, 56), control2: p(32, 61), transform: m); c.closeSubpath(); return c
        }
        let pale = vane { $0.addCurve(to: p(72, 6), control1: p(14, 36), control2: p(34, 10), transform: m) }
        let dark = vane { $0.addCurve(to: p(72, 6), control1: p(30, 40), control2: p(46, 24), transform: m) }
        let quill = CGMutablePath(); quill.move(to: p(7, 73), transform: m); quill.addCurve(to: p(68, 10), control1: p(22, 50), control2: p(42, 28), transform: m)
        func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
        func add(_ path: CGPath, fill: CGColor?, stroke: CGColor?, _ w: CGFloat) {
            let s = CAShapeLayer(); s.path = path; s.fillColor = fill; s.strokeColor = stroke; s.lineWidth = w; s.lineCap = .round; s.lineJoin = .round; body.addSublayer(s)
        }
        // Two edges: the light one is seen on dark windows, the dark one on light windows.
        add(quill, fill: nil, stroke: rgb(0xffffff, 0.85), 2.6 * k + 2)
        add(pale, fill: nil, stroke: rgb(0x5b2a3c, 0.75), 1.8)
        add(pale, fill: rgb(0xfff4d6), stroke: nil, 0); add(dark, fill: rgb(0xe2b866), stroke: nil, 0)
        add(quill, fill: nil, stroke: rgb(0x5b2a3c), 2.6 * k)
        body.shadowColor = rgb(0); body.shadowOpacity = 0.35; body.shadowRadius = 2.5; body.shadowOffset = CGSize(width: 0, height: -1)
    }
    private func sharpen() {
        let s = window.backingScaleFactor
        func all(_ l: CALayer) { l.contentsScale = s; l.sublayers?.forEach(all) }
        window.contentView?.layer.map(all)
    }

    // MARK: states

    func take(_ c: Cue, busy: Bool) {
        let spot = c.frame.flatMap { Spot.tip(on: Spot.flip($0, top: NSScreen.screens.first?.frame.height ?? 0), screens()) }
        switch c.kind {
        case .work: enter(.working(c.label), at: spot)
        case .ask: enter(.asking, at: spot)
        case .end: if case .failed = state { return }; if busy { enter(.thinking) } else if !c.label.isEmpty { fail(c.label) } else { finish() }
        }
    }
    func think() { enter(.thinking) }
    func finish() { guard state != .hidden else { return }; enter(.done); after(0.9) { $0.rest() } }
    func fail(_ why: String) { enter(.failed(why)); after(2.4) { $0.rest() } }
    func hide() { talking = false; enter(.hidden) }
    /// Self-test: everything but showing the window.
    var unseen = false
    private func rest() { enter(talking ? .listening : .hidden) }
    private func after(_ s: Double, _ f: @escaping (Feather) -> Void) {
        let me = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if let self, self.turn == me { f(self) } }
    }

    private func enter(_ s: State, at p: CGPoint? = nil) {
        let was = state, now = CACurrentMediaTime()
        turn += 1; state = s; since = now
        if s == .hidden { link?.invalidate(); link = nil; window.orderOut(nil); return }
        if was == .hidden { let h = home(); tip = h; to = h; from = h; lasts = 0 }
        // Without a control it stays where it is; to listen it goes home.
        if let goal = p ?? (s == .listening ? home() : nil), goal != to {
            from = tip; to = goal; started = now; lasts = still() ? 0 : Spot.glideTime(tip, goal)
        }
        write(s); tick(now)
        if unseen { return }
        if !window.isVisible { window.orderFrontRegardless() }
        if link == nil, let v = window.contentView as? Pane { link = v.displayLink(target: v, selector: #selector(Pane.tick)); link?.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60); link?.add(to: .main, forMode: .common) }
        link?.isPaused = false
    }

    private var text: String {
        switch state { case .working(let t), .failed(let t): return t; case .listening: return "Listening"; default: return "" }
    }
    private var pillSize: CGSize {
        if state == .thinking { return CGSize(width: 43, height: 22) }
        return text.isEmpty ? .zero : CGSize(width: min(240, ceil((text as NSString).size(withAttributes: [.font: Self.font]).width) + 21), height: 22)
    }
    private func write(_ s: State) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let z = pillSize
        pill.isHidden = z == .zero; pill.bounds = CGRect(origin: .zero, size: z); pill.anchorPoint = .zero
        words.string = text; words.isHidden = text.isEmpty; words.frame = CGRect(x: 10, y: 3, width: max(0, z.width - 19), height: 16)
        dots.forEach { $0.isHidden = s != .thinking }
        CATransaction.commit()
    }

    /// One picture. Called by the display, or by the self-test with its own clock.
    func tick(_ now: Double) {
        guard state != .hidden else { return }
        let calm = still(), age = now - since, t = lasts > 0 ? CGFloat((now - started) / lasts) : 1
        tip = t >= 1 ? to : Spot.glide(from, to, t)
        var angle: CGFloat = 0, fade: CGFloat = 1, lift: CGFloat = 0
        switch state {
        case .listening:
            let loud = CGFloat(min(1, Self.level * 14)); sway += (loud - sway) * 0.2
            if !calm { angle = sin(age * 2.6) * (0.05 + sway * 0.38) }
        case .thinking: if !calm { lift = sin(age * 3) * 2.5 }
        case .done:
            let k = CGFloat(min(1, age / 0.35)); if !calm { angle = -0.6 * k * (2 - k) }
            fade = 1 - CGFloat(min(1, max(0, (age - 0.45) / 0.4)))
        case .failed: fade = 1 - CGFloat(min(1, max(0, (age - 1.9) / 0.45)))
        default: break
        }
        let l = Spot.layout(tip: tip, label: pillSize, screen: Spot.screen(for: tip, screens())), mid = CGPoint(x: Self.box.width / 2, y: Self.box.height / 2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        body.position = CGPoint(x: mid.x, y: mid.y + lift)
        body.setAffineTransform(CGAffineTransform(scaleX: l.mirrorX ? -1 : 1, y: l.mirrorY ? -1 : 1).rotated(by: angle))
        pill.position = CGPoint(x: mid.x + l.label.x - tip.x, y: mid.y + l.label.y - tip.y)
        if state == .thinking { for (i, d) in dots.enumerated() { d.opacity = calm ? 0.9 : Float(0.35 + 0.65 * max(0, sin(age * 5 - Double(i) * 0.9))) } }
        CATransaction.commit()
        window.alphaValue = fade
        window.setFrameOrigin(CGPoint(x: tip.x - mid.x, y: tip.y - mid.y))
        // At rest on a control nothing moves, so nothing is drawn.
        switch state { case .working, .asking: if t >= 1 { link?.isPaused = true }; default: break }
    }
}
