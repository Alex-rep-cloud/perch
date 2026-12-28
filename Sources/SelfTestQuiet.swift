import AppKit

/// Tests that show a window, take the focus or use the mouse, only while nobody is at the Mac.
extension SelfTest {
    /// What the person has on the clipboard, in memory only, while a test needs the clipboard. Nil when a part of it cannot be kept, as with a file another app still has to deliver.
    final class ClipKeep {
        private var items: [[(NSPasteboard.PasteboardType, Data)]] = []; private var mine: Int; private let lock = NSLock()
        static var free: Bool { NSPasteboard.general.accessBehavior == .alwaysAllow }
        init?() {
            let p = NSPasteboard.general; mine = p.changeCount; guard Self.free else { return nil }
            for i in p.pasteboardItems ?? [] {
                var one: [(NSPasteboard.PasteboardType, Data)] = []
                for t in i.types { guard !t.rawValue.contains("promise"), let d = i.data(forType: t) else { return nil }; one.append((t, d)) }
                items.append(one)
            }
            if mine != p.changeCount || (items.isEmpty && !(p.types ?? []).isEmpty) { return nil }
        }
        var untouched: Bool { NSPasteboard.general.changeCount == mine }
        /// Puts it back, if what is there now is the test's: `count` as the test saw it. True when every kind of data is there again, byte for byte.
        @discardableResult func back(_ count: Int) -> Bool {
            lock.lock(); defer { lock.unlock() }; let p = NSPasteboard.general; if p.changeCount == mine { return true }; guard p.changeCount == count else { return false }
            p.clearContents(); if !items.isEmpty { p.writeObjects(items.map { one in let i = NSPasteboardItem(); for (t, d) in one { i.setData(d, forType: t) }; return i }) }
            mine = p.changeCount
            return (p.pasteboardItems ?? []).count == items.count && zip(p.pasteboardItems ?? [], items).allSatisfy { i, one in one.allSatisfy { i.data(forType: $0.0) == $0.1 } }
        }
    }
    /// Where a test notes that it holds the button, so that it never stays down when the test is stopped.
    static let heldFile = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perch-test-held")
    /// Notices a real hand: events that come from no program.
    final class Lookout {
        private let lock = NSLock(); private var _seen = false, _last = nowMs(); private var tap: CFMachPort?; var what = "", then: () -> Void = {}
        var seen: Bool { lock.lock(); defer { lock.unlock() }; return _seen }
        var last: Double { lock.lock(); defer { lock.unlock() }; return _last }          // when a hand was last seen
        init?() {
            let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
            guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: types.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) }, callback: { _, type, e, me in
                let l = Unmanaged<Lookout>.fromOpaque(me!).takeUnretainedValue()
                if type == .tapDisabledByTimeout { l.lock.lock(); if let t = l.tap { CGEvent.tapEnable(tap: t, enable: true) }; l.lock.unlock() }
                else if e.getIntegerValueField(.eventSourceUnixProcessID) == 0, e.getIntegerValueField(.eventSourceUserData) == 0, l.isHand(type) { l.lock.lock(); let new = !l._seen; l._seen = true; if new { l.what = "\(type.rawValue) at \(e.location) source \(e.getIntegerValueField(.eventSourceStateID))" }; l._last = nowMs(); l.lock.unlock(); if new { l.then() } }
                return Unmanaged.passUnretained(e)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
            tap = t; CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        }
        /// A click or key at once; movement once there are three in half a second. A hand makes dozens, macOS itself a single one, as when its screenshot tool opens.
        private var moves: [Double] = []
        private func isHand(_ t: CGEventType) -> Bool {
            guard t == .mouseMoved || t == .leftMouseDragged else { return true }
            lock.lock(); defer { lock.unlock() }; let now = nowMs(); moves = moves.filter { now - $0 < 500 } + [now]; return moves.count >= 3
        }
        func reset() { lock.lock(); _seen = false; lock.unlock() }
    }

    /// `selftest quietly <parts> <results>`: runs the parts listed in a file, one a line, each once the Mac has been left alone for a minute. A touch ends the part at once, gives the focus back and tries it again later.
    /// What passed is noted in <results> and not repeated. Needs Perch's own permissions, so start it with `open -n`.
    static func quietly() -> Never {
        let a = CommandLine.arguments, results = URL(fileURLWithPath: a[4]), app = NSApplication.shared; app.setActivationPolicy(.prohibited)
        let parts = ((try? String(contentsOfFile: a[3], encoding: .utf8)) ?? "").split(separator: "\n").map(String.init), limit = nowMs() + 90 * 60_000
        guard let watch = Lookout() else { print("FAIL  Perch has no permission to notice a hand"); exit(1) }
        func note(_ s: String) { print(s); if let h = try? FileHandle(forWritingTo: results) { h.seekToEndOfFile(); h.write(Data((s + "\n").utf8)); try? h.close() } }
        if !FileManager.default.fileExists(atPath: results.path) { FileManager.default.createFile(atPath: results.path, contents: nil) }
        func end(_ pid: pid_t) { var kids = [pid_t](repeating: 0, count: 64); let n = proc_listchildpids(pid, &kids, 256); kids.prefix(max(0, Int(n))).filter { $0 > 0 }.forEach(end); kill(pid, SIGTERM) }
        Thread.detachNewThread {
            var bad = 0, calm = a.last == "now" ? 5_000.0 : 60_000        // "now": the person has said that they are away
            for part in parts where !((try? String(contentsOf: results, encoding: .utf8)) ?? "").contains("passed: \(part)\n") {
                while true {
                    while nowMs() - watch.last < calm || Engine.locked { if nowMs() > limit { note("LEFT: \(part) and what follows, no quiet minute"); exit(75) }; usleep(200_000) }
                    let front = NSWorkspace.shared.frontmostApplication, p = Process(), out = Pipe(); var text = Data()
                    p.executableURL = Bundle.main.executableURL; p.arguments = ["selftest"] + part.split(separator: " ").map(String.init); p.standardOutput = out; p.standardError = FileHandle.nullDevice
                    watch.reset(); watch.then = { if p.isRunning { end(p.processIdentifier) } }
                    try? p.run(); text = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); watch.then = {}
                    Hand.marker = heldFile; if Hand.recover() { print("      let go of the button the stopped test had held") }
                    if !watch.seen, CGEventSource.buttonState(.combinedSessionState, button: .left) { try? Data("0 0".utf8).write(to: heldFile); Hand.recover(); note("   info  the button was down after \(part); let go") }
                    let now = NSWorkspace.shared.frontmostApplication
                    if let front, now?.processIdentifier != front.processIdentifier, now == nil || now?.bundleIdentifier == Bundle.main.bundleIdentifier { front.activate(options: []) }
                    if watch.seen { note("interrupted: \(part) by \(watch.what)"); calm = 60_000; continue }
                    let s = String(decoding: text, as: UTF8.self), lines = s.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    if p.terminationStatus == 0 { note("passed: \(part)\n   \(lines.filter { $0.hasPrefix("ok") }.count) checks") } else { bad += 1; note("FAILED: \(part)") }
                    for (i, l) in lines.enumerated() where ["FAIL", "NOT RUN", "info", "time"].contains(where: l.hasPrefix) || (i > 0 && lines[i - 1].hasPrefix("FAIL")) { note("   " + l) }
                    break
                }
            }
            note("END, \(bad) failed"); exit(bad == 0 ? 0 : 1)
        }
        app.run(); exit(2)
    }
}
