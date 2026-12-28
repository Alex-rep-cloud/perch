import AppKit
import Carbon.HIToolbox

/// The real mouse, for dragging only, and the person's right to take it back at any moment.
/// While Perch drags it is told that the mouse moved, a button or a key was pressed; never kept, and never which key, except Escape.
final class Hand {
    static let takenOver = "the user took the mouse back, so the drag was cancelled"
    /// The person took over. Called once a drag, on any thread.
    var onTakeover: () -> Void = {}

    // Self-test: stand-ins for the event stream, the hardware and the pointer.
    var send: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }, place: () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero }
    var watches = true
    var hands: () -> Bool = {           // a button or a modifier is down on the hardware itself
        [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.hidSystemState, button: $0) } || !CGEventSource.flagsState(.hidSystemState).intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
    }
    var idle: () -> Double = { [CGEventType.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp, .keyDown].map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) * 1000 }.min() ?? 0 }
    static var most = 4000.0            // no button stays down longer than this
    static var goesBack = true          // self-test only: off shows what Escape does by itself
    /// Exists only while the button is down, so that the next launch can tell that Perch went away in the middle of a drag.
    static var marker: URL?
    /// At launch: lets go of a button that a crash left down. Nothing when the button is up, or when no drag of Perch's was cut off.
    @discardableResult static func recover() -> Bool {
        guard let m = marker, let s = try? String(contentsOf: m, encoding: .utf8) else { return false }
        try? FileManager.default.removeItem(at: m)
        let n = s.split(separator: " ").compactMap { Double($0) }
        guard n.count == 2, CGEventSource.buttonState(.combinedSessionState, button: .left) else { return false }
        let h = Hand(), p = CGPoint(x: n[0], y: n[1]), at = h.place()
        h.press(CGKeyCode(kVK_Escape), []); usleep(30_000)
        h.post(.leftMouseDragged, p, from: at); usleep(12_000); h.post(.leftMouseUp, p, from: p); h.post(.mouseMoved, at, from: p)
        return true
    }
    private func mark(_ p: CGPoint?) {
        guard let m = Self.marker else { return }
        if let p { try? Data("\(p.x) \(p.y)".utf8).write(to: m) } else { try? FileManager.default.removeItem(at: m) }
    }

    private enum Watch { case off, waiting, armed }
    private let lock = NSRecursiveLock()
    private var watch = Watch.off, moved: [(at: Double, by: Double)] = [], lastForeign = 0.0
    private var tap: CFMachPort?
    private var held: (from: CGPoint, at: CGPoint, turn: Int)?, toolOpen = false, turn = 0
    private var over: Fail?             // why this drag may not go on

    /// Our events must not mute the person's own mouse and keyboard, which macOS does for a moment by default.
    private static let source: CGEventSource? = {
        let s = CGEventSource(stateID: .combinedSessionState); s?.localEventsSuppressionInterval = 0
        for state in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] { s?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents], state: state) }
        return s
    }()
    private func locked<T>(_ f: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try f() }

    // MARK: watching for the person

    /// False when macOS does not let Perch notice the person: then the mouse stays theirs.
    private func listen() -> Bool {
        if !watches { return true }
        if let tap { CGEvent.tapEnable(tap: tap, enable: true); return CGEvent.tapIsEnabled(tap: tap) }
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        let cb: CGEventTapCallBack = { _, type, e, me in
            let h = Unmanaged<Hand>.fromOpaque(me!).takeUnretainedValue()
            // While the tap was off, something of the person's may have been missed.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { h.deaf() } else { h.noticed(type, e) }
            return Unmanaged.passUnretained(e)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: types.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) }, callback: cb, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let ready = DispatchSemaphore(value: 0), th = Thread { CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes); ready.signal(); CFRunLoopRun() }
        th.qualityOfService = .userInteractive; th.start(); ready.wait()
        tap = t; CGEvent.tapEnable(tap: t, enable: true)
        return CGEvent.tapIsEnabled(tap: t)
    }
    private func deaf() { if locked({ watch != .off }) { cancel(Fail("macOS stopped telling Perch what the mouse does, so the drag was cancelled")) } }

    /// Every event of the session passes here; Perch's own carry its mark.
    func noticed(_ type: CGEventType, _ e: CGEvent) {
        if e.getIntegerValueField(.eventSourceUserData) == Input.mark { return }
        let now = nowMs(), escape = type == .keyDown && e.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape)
        let by = hypot(Double(e.getIntegerValueField(.mouseEventDeltaX)), Double(e.getIntegerValueField(.mouseEventDeltaY)))
        let meant = locked { () -> Bool in
            guard watch != .off else { return false }
            let motion = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type)
            if !motion || by > 0 { lastForeign = now }
            if watch == .waiting { return escape }
            if !motion { return true }
            // One point is a nudged desk; more is a hand.
            moved.append((now, by)); moved.removeAll { now - $0.at > 300 }
            return moved.reduce(0) { $0 + $1.by } > 4
        }
        if meant { takeover(escaped: escape) }
    }
    private func takeover(escaped: Bool) { if cancel(Fail(Self.takenOver, refused: true), escaped: escaped) { onTakeover() } }

    // MARK: a drag, from the first look at the hand to the last

    /// Waits until the person's hand is off the mouse and the keys; from then on any touch takes over.
    func begin(_ check: () throws -> Void) throws {
        if IsSecureEventInputEnabled() && watches { throw Fail("a password field is in use somewhere, so Perch could not notice Escape; nothing was dragged") }
        locked { over = nil; moved = []; held = nil; toolOpen = false; turn += 1; lastForeign = nowMs() - idle(); watch = .waiting }
        do {
            guard listen() else { throw Fail("macOS does not let Perch notice when the user takes the mouse, so it does not use it") }
            let end = nowMs() + 3000
            while true {
                try check(); try locked { if let over { throw over } }
                if !hands(), locked({ nowMs() - lastForeign > 250 }) { break }
                if nowMs() > end { throw Fail("the user is using the mouse or the keyboard, so nothing was dragged. Ask them to let go for a moment.") }
                usleep(10_000)
            }
            locked { moved = []; watch = .armed }
        } catch { finish(nil); throw error }
    }
    /// The last of it. `back`: where the pointer was, unless the person has it now.
    func finish(_ back: CGPoint?) {
        if locked({ held != nil || toolOpen }) { cancel(Fail("the drag did not finish")) }
        if let back, locked({ over?.msg != Self.takenOver }) { post(.mouseMoved, back, from: place()) }
        locked { watch = .off; if let tap { CGEvent.tapEnable(tap: tap, enable: false) } }
    }
    /// Whether the person took over since `begin`.
    var taken: Bool { locked { over?.msg == Self.takenOver } }

    private func post(_ t: CGEventType, _ p: CGPoint, from: CGPoint) {
        guard let e = CGEvent(mouseEventSource: Self.source, mouseType: t, mouseCursorPosition: p, mouseButton: .left) else { return }
        e.flags = []            // a held ⌥ would turn a move into a copy
        e.setIntegerValueField(.eventSourceUserData, value: Input.mark)
        if t == .leftMouseDown || t == .leftMouseUp { e.setIntegerValueField(.mouseEventClickState, value: 1) }
        else { e.setIntegerValueField(.mouseEventDeltaX, value: Int64((p.x - from.x).rounded())); e.setIntegerValueField(.mouseEventDeltaY, value: Int64((p.y - from.y).rounded())) }
        send(e)
    }
    /// One key of the system's own: the area shortcut, and Escape.
    private func press(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: Self.source, virtualKey: code, keyDown: down)
            e?.flags = flags; e?.setIntegerValueField(.eventSourceUserData, value: Input.mark); if let e { send(e) }
        }
    }
    /// Opens the selection tool. Once it was seen, Escape is owed until something was selected.
    func openTool(_ code: CGKeyCode, _ flags: CGEventFlags) throws { try locked { if let over { throw over }; press(code, flags) } }
    func toolIsOpen() throws { try locked { toolOpen = true; if let over { throw over } } }
    /// The tool came up after all, when nobody wanted it any more.
    func closeTool() { locked { toolOpen = false }; press(CGKeyCode(kVK_Escape), []) }

    /// 250 to 900 ms, by the way it has to go.
    static func time(_ d: Double) -> Double { min(900, max(250, 200 + d * 0.8)) }

    /// Move, press, drag, let go. `check` may stop it anywhere until the button is up; `last` is asked once, just before letting go.
    func drag(_ a: CGPoint, _ b: CGPoint, check: () throws -> Void, last: () throws -> Void = {}) throws {
        do {
            func rest(_ ms: Double) throws { let end = nowMs() + ms; repeat { try check(); try locked { if let over { throw over } }; usleep(8000) } while nowMs() < end }
            func to(_ t: CGEventType, _ p: CGPoint, _ from: CGPoint) throws { try locked { if let over { throw over }; if t == .leftMouseDragged { held?.at = p }; post(t, p, from: from) } }
            func glide(_ t: CGEventType, _ a: CGPoint, _ b: CGPoint, _ ms: Double) throws {
                let t0 = nowMs(); var was = a
                while true {
                    let k = min(1, (nowMs() - t0) / ms), s = k * k * (3 - 2 * k), p = k == 1 ? b : CGPoint(x: a.x + (b.x - a.x) * s, y: a.y + (b.y - a.y) * s)
                    try check(); try to(t, p, was); was = p
                    if k == 1 { return }; usleep(8000)
                }
            }
            let from = place(); try glide(.mouseMoved, from, a, min(250, Self.time(hypot(a.x - from.x, a.y - from.y)) / 2)); try rest(60)
            let me = try locked { () -> Int in
                if let over { throw over }
                turn += 1; held = (a, a, turn); mark(a); post(.leftMouseDown, a, from: a); return turn
            }
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + Self.most / 1000) { [weak self] in
                guard let self, self.locked({ self.held?.turn == me }) else { return }
                self.cancel(Fail("the drag took too long and was cancelled"))
            }
            try rest(120)                   // apps wait to see whether it is a click
            try glide(.leftMouseDragged, a, b, Self.time(hypot(b.x - a.x, b.y - a.y)))
            // The one below has to notice first.
            try rest(80); try to(.leftMouseDragged, b, b); try rest(80); try last()
            try locked { if let over { throw over }; held = nil; toolOpen = false; post(.leftMouseUp, b, from: b); mark(nil) }
            usleep(30_000)
        } catch { cancel(error as? Fail ?? Fail(error.localizedDescription)); if let why = locked({ over }) { throw why }; throw error }
    }

    /// Ends whatever is under way: Escape first, then back to where it began, then the button. So nothing is dropped, not even by an app that ignores Escape.
    /// `escaped`: the person's own Escape was already there. True only for the first who asks.
    @discardableResult func cancel(_ why: Fail, escaped: Bool = false) -> Bool {
        locked {
            guard over == nil, watch != .off || held != nil else { return false }
            over = why
            let h = held; held = nil
            if h != nil || toolOpen { if !escaped { press(CGKeyCode(kVK_Escape), []) }; toolOpen = false }
            guard let h else { return true }
            usleep(30_000)
            if Self.goesBack { post(.leftMouseDragged, h.from, from: h.at); usleep(12_000) }
            post(.leftMouseUp, Self.goesBack ? h.from : h.at, from: h.from); mark(nil)
            post(.mouseMoved, h.at, from: h.from)          // and the pointer to where the person took it
            return true
        }
    }
    /// Quitting, or being told to.
    func letGo() { if locked({ held != nil || toolOpen }) { cancel(Fail("Perch is quitting")) } }
    var holding: Bool { locked { held != nil } }
}
