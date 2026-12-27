import AppKit

/// One Perch at a time. A second one, perhaps an old copy, would take over the connection to Claude Code and answer the same shortcuts.
enum Twin {
    struct Other { let pid: pid_t, started: Double, args: Int, path: String }
    /// The one to give way to: the app itself, not a self-test or the Claude Code bridge, and started before this one.
    static func first(_ all: [Other], me: Other) -> Other? {
        all.filter { $0.pid != me.pid && $0.args == 1 && ($0.started, $0.pid) < (me.started, me.pid) }.min { $0.started < $1.started }
    }
    /// Waits a little, because after a restart the old one may still be closing.
    static func running(wait ms: Double = 4000, _ list: () -> [Other] = all, me: Other? = look(getpid())) -> Other? {
        guard let me else { return nil }
        let end = nowMs() + ms
        while let o = first(list(), me: me) { if nowMs() > end { return o }; usleep(100_000) }
        return nil
    }
    static func all() -> [Other] {
        // Asked anew each time: a list kept by AppKit is not refreshed while the main thread waits.
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, n)).compactMap { p in
            var b = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(p, &b, UInt32(b.count)) > 0, case let path = String(cString: b), path.hasSuffix("/Contents/MacOS/perch"),
                  Bundle(path: String(path.dropLast("/Contents/MacOS/perch".count)))?.bundleIdentifier == Bundle.main.bundleIdentifier else { return nil }
            return look(p)
        }
    }
    static func look(_ p: pid_t) -> Other? {
        var i = proc_bsdinfo(), b = [CChar](repeating: 0, count: 4096)
        guard proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0, i.pbi_status != 5, proc_pidpath(p, &b, UInt32(b.count)) > 0 else { return nil }     // 5: ended
        var mib = [CTL_KERN, KERN_PROCARGS2, p], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var d = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &d, &size, nil, 0) == 0 else { return nil }
        return Other(pid: p, started: Double(i.pbi_start_tvsec) + Double(i.pbi_start_tvusec) / 1e6, args: Int(d.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }), path: String(cString: b))
    }
    /// True when this one is leaving. Says so for some seconds, without waiting for an answer.
    static func leave() -> Bool {
        guard let o = running() else { return false }
        NSLog("Perch: already running as \(o.pid) from \(o.path); this copy closes")
        let a = NSAlert(); a.messageText = "Perch is already running"
        a.informativeText = "This copy will close. The one that is running:\n" + o.path.replacingOccurrences(of: "/Contents/MacOS/perch", with: "").replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let t = Timer(timeInterval: 8, repeats: false) { _ in exit(0) }; RunLoop.main.add(t, forMode: .common)
        NSApp.activate(ignoringOtherApps: true); a.runModal(); exit(0)
    }
}
