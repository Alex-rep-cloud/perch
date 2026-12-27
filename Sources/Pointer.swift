import AppKit

/// Notes what the person points at and clicks while a conversation is on. It never sees keystrokes.
final class Pointer {
    private struct Item { let at: Double; let what: String; let click: Bool }
    private let engine: Engine, q = DispatchQueue(label: "perch.pointer", qos: .userInitiated)
    private var items: [Item] = [], timer: DispatchSourceTimer?, monitor: Any?
    private var spot = CGPoint.zero, since = 0.0, noted = false, last: (at: Double, p: CGPoint)?
    init(engine: Engine) { self.engine = engine }

    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now(), repeating: 0.1)
        t.setEventHandler { [weak self] in self?.tick() }
        q.async { self.items = []; self.last = nil; self.noted = true; self.spot = CGEvent(source: nil)?.location ?? .zero }     // where it already rests is not pointing
        t.resume(); timer = t
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            guard let self, let c = e.cgEvent, c.getIntegerValueField(.eventSourceUserData) != Input.mark else { return }     // not Perch's own clicks
            let p = c.location, now = nowMs()
            self.q.async { self.last = (now, p); if let d = self.engine.describe(at: p) { self.add(Item(at: now, what: d, click: true)) } }
        }
    }
    func stop() {
        timer?.cancel(); timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        q.async { self.items = []; self.last = nil }
    }

    private func tick() {
        guard let p = CGEvent(source: nil)?.location else { return }
        let now = nowMs()
        if hypot(p.x - spot.x, p.y - spot.y) > 5 { spot = p; since = now; noted = false; return }
        if !noted && now - since > 300 { noted = true; last = (since, p); if let d = engine.describe(at: p) { add(Item(at: since, what: d, click: false)) } }
    }
    private func add(_ i: Item) {
        if let l = items.last, l.what == i.what, l.click == i.click, i.at - l.at < 3000 { return }
        items.append(i); if items.count > 40 { items.removeFirst() }
    }

    /// Where the person last rested the pointer or clicked, whatever is there, if that was after `t`.
    func place(since t: Double) -> CGPoint? { q.sync { last.flatMap { $0.at >= t ? $0.p : nil } } }

    /// What was shown since the last call, timed against the sentence that began at `start`.
    func collect(sentence start: Double) -> (text: String?, clicked: Bool) {
        q.sync {
            let recent = items.filter { nowMs() - $0.at < 60_000 }.suffix(20)
            items = []
            if recent.isEmpty { return (nil, false) }
            return (recent.map { i in
                let d = (i.at - start) / 1000
                return (d < 0 ? String(format: "%.1fs before speaking", -d) : String(format: "%.1fs into speaking", d)) + ": " + (i.click ? "clicked " : "pointed at ") + i.what
            }.joined(separator: "\n"), recent.contains(where: \.click))
        }
    }
}
