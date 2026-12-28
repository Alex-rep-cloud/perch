import AppKit
import ApplicationServices

/// Listens to an app's own UI events, so we continue the moment it is done instead of sleeping.
final class Watcher {
    private let lock = NSLock()
    private var last = 0.0
    private var observer: AXObserver?
    private(set) var live = false

    private static let loop: CFRunLoop = {
        var rl: CFRunLoop!
        let ready = DispatchSemaphore(value: 0)
        let t = Thread {
            rl = CFRunLoopGetCurrent()
            RunLoop.current.add(NSMachPort(), forMode: .default)
            ready.signal()
            while true { CFRunLoopRunInMode(.defaultMode, 3600, false) }
        }
        t.qualityOfService = .userInteractive
        t.start(); ready.wait()
        return rl
    }()

    init(pid: pid_t, app: AXUIElement) {
        var o: AXObserver?
        let cb: AXObserverCallback = { _, _, _, ctx in
            let w = Unmanaged<Watcher>.fromOpaque(ctx!).takeUnretainedValue()
            w.lock.lock(); w.last = nowMs(); w.lock.unlock()
        }
        guard !AX.onMain, AXObserverCreate(pid, cb, &o) == .success, let o else { return }
        let me = Unmanaged.passRetained(self).toOpaque()   // kept alive: a callback may still be in flight
        for n in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification,
                  kAXValueChangedNotification, kAXUIElementDestroyedNotification, kAXCreatedNotification, kAXLayoutChangedNotification,
                  kAXSelectedChildrenChangedNotification, kAXSelectedRowsChangedNotification, kAXTitleChangedNotification,
                  kAXMenuOpenedNotification, kAXSheetCreatedNotification, "AXLoadComplete"] {
            if AXObserverAddNotification(o, app, n as CFString, me) == .success { live = true }
        }
        CFRunLoopAddSource(Self.loop, AXObserverGetRunLoopSource(o), .defaultMode)
        observer = o
    }

    /// When the app last reported a change.
    var changed: Double { lock.lock(); defer { lock.unlock() }; return last }

    func stop() {
        if let observer { CFRunLoopRemoveSource(Self.loop, AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil
    }

    /// Returns once the UI has been quiet for `quiet` ms, or right after `first` ms if nothing happens.
    /// False when it was still changing at the end.
    @discardableResult func settle(since t0: Double, first: Double = 50, quiet: Double = 25, max: Double = 500) -> Bool {
        while true {
            let now = nowMs()
            lock.lock(); let l = last; lock.unlock()
            if now - t0 > max { return false }
            if l >= t0 { if now - l >= quiet { return true } } else if now - t0 >= first { return true }
            usleep(3000)
        }
    }
}
